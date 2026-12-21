# Secure Incident Tracker

[![CI](https://github.com/AnonymousPizzamon/secure-incident-tracker/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/AnonymousPizzamon/secure-incident-tracker/actions/workflows/ci.yml)

A small incident tracker. Users register, log in, and keep a list of security events, each with a
severity, a status, a source, and the time it happened. Every event belongs to the account that
created it, and no other account can read, change, or delete it.

The backend is a Spring Boot REST API on PostgreSQL with JWT authentication. The frontend is two
React pages, there to show the API working.

![Dashboard showing stats, the event form, filters, and the event table](docs/img/dashboard.png)

## What it does

- register and log in, with passwords stored as BCrypt hashes
- create, edit, and delete events
- filter by severity, status, source, and date range
- stats for the account: total, count by severity, count by status, most recent event
- every query is limited to the logged in user's own records

![Logging in, creating an event, filtering, editing, and deleting](docs/img/demo.gif)

## Stack

- Java 21, Spring Boot 4 (Web MVC, Data JPA, Security, Validation, Actuator)
- PostgreSQL 18
- JWT, signed and parsed with jjwt
- React 19, TypeScript, Vite
- JUnit and RestTestClient, run against a real PostgreSQL database
- GitHub Actions
- Docker (multi-stage build) and Docker Compose

## How a request is handled

```text
React dashboard
      |  Authorization: Bearer <jwt>
      v
JwtAuthenticationFilter   checks signature and expiry, loads the user
Authorization rules       public route or authenticated, 401 otherwise
Controller                http only, gets the owner from the token
Service                   business logic, maps entities to DTOs
Repository                queries that always include the owner
      |
      v
PostgreSQL
```

There are no sessions. Each request carries its own token and the server keeps no login state.
Controllers never return a JPA entity. Every response is a DTO, so a field like the password hash
can't end up in a response by accident.

## Security

### Ownership

A logged in user can only reach their own events, and the backend is what enforces it.

No endpoint accepts a user id. `CurrentUserProvider` takes the username from the verified token and
loads that user, and a `userId` sent in a request body is ignored. Every query that reads events
takes the owner as a condition. A lookup by id is `findByIdAndUser`, so another user's row is never
loaded in the first place, and update and delete go through that same lookup before they change
anything.

Asking for someone else's event returns 404, the same response as an id that doesn't exist. A 403
would confirm the record is there.

```console
$ curl -s localhost:8080/events/1 -H "Authorization: Bearer $OWNER_TOKEN"
{"id":1,"userId":1,"title":"Failed login burst","severity":"HIGH", ...}

$ curl -s localhost:8080/events/1 -H "Authorization: Bearer $OTHER_TOKEN"
{"error":"Not Found","message":"Event not found","status":404,"timestamp":"2026-11-16T23:04:23.5169503"}

$ curl -s localhost:8080/events/99999 -H "Authorization: Bearer $OWNER_TOKEN"
{"error":"Not Found","message":"Event not found","status":404,"timestamp":"2026-11-16T23:04:23.9684486"}
```

The tests assert this for read, update, and delete, and check that the other user's record is
unchanged afterwards.

### Forged tokens

`security/auth_scan.py` sends the running API six requests that should never get through: no auth
header, a string that isn't a JWT, a real token with a tampered signature, an unsigned `alg: none`
token, a token signed with the wrong key, and an expired token. Each one has to come back 401.

Run against the commit before the fix, they all came back 403. Spring Security answers 403 when no
authentication entry point is configured.

![Scanner output before the fix, six checks failing with 403](docs/img/scanner-before-403.png)

The fix was an entry point in `SecurityConfig` that answers 401.

![SecurityConfig filter chain with the 401 entry point highlighted](docs/img/securityconfig-401.png)

![Scanner output after the fix, 7 of 7 passing](docs/img/scanner-401.png)

The status matters to the frontend. It treats 401 as an expired session, drops the stored token,
and sends the user back to the login page.

### Also in place

- login fails with one message for a wrong username and a wrong password
- validation errors name the field. Anything unexpected returns a generic message and is logged on
  the server
- `/actuator/health` is the only actuator endpoint exposed, and it returns status only
- the database password and the JWT signing key come from environment variables

### Known limits

- a token can't be revoked. It is valid for 24 hours, and logging out only deletes the browser's copy
- the token is kept in localStorage, where a script injected into the page could read it
- the dashboard shows the 20 newest events. The API supports paging, the UI has no pager yet
- Hibernate creates the tables (`ddl-auto=update`), there is no migration tool

## API

| Method | Path | Auth | Result |
|---|---|---|---|
| POST | `/auth/register` | no | 201 with id, username, email |
| POST | `/auth/login` | no | 200 with `token` |
| GET | `/users/me` | yes | the logged in user |
| POST | `/events` | yes | 201 with the created event |
| GET | `/events` | yes | one page of the caller's events |
| GET | `/events/stats` | yes | counts for the caller's events |
| GET | `/events/{id}` | yes | one event |
| PUT | `/events/{id}` | yes | the updated event |
| DELETE | `/events/{id}` | yes | 204 |
| GET | `/actuator/health` | no | status only |

Authenticated calls send `Authorization: Bearer <token>`. Registering takes `username`, `email`,
and a `password` of at least 8 characters.

Body for `POST /events`:

```json
{
  "title": "Failed login burst",
  "severity": "HIGH",
  "incidentStatus": "UNRESOLVED",
  "sourceName": "auth-service",
  "description": "Five failed logins for one account inside a minute",
  "originIp": "203.0.113.24",
  "eventTimestamp": "2026-11-14T09:30:00"
}
```

Only `title` and `severity` are required. `severity` is `INFO`, `LOW`, `MEDIUM`, `HIGH`, or
`CRITICAL`. `incidentStatus` is `UNRESOLVED` (the default), `IN_PROGRESS`, or `RESOLVED`. The
response adds `id`, `userId`, and `timeCreated`.

`PUT /events/{id}` replaces the whole record, so `incidentStatus` is required there too. It has no
default on update, a missing one is a 400 rather than a silent reset to `UNRESOLVED`.

`PUT` replaces the record, so send every field you want to keep. `eventTimestamp` is fixed at
creation and `PUT` doesn't take it.

`GET /events` accepts any mix of these:

| Parameter | Matches |
|---|---|
| `severity`, `incidentStatus`, `sourceName` | the exact value |
| `startDate`, `endDate` | `eventTimestamp` inside the range, both ends included. ISO date time, `2026-11-01T00:00:00` |
| `page`, `size` | paging. Pages start at 0, 20 per page |
| `sort` | `timeCreated`, `eventTimestamp`, `title`, or `sourceName`, with `,asc` or `,desc`. Newest first by default, any other field is a 400 |

The events come back in `content`, next to a `page` object:

```json
"page": { "size": 20, "number": 0, "totalElements": 3, "totalPages": 1 }
```

`GET /events/stats`:

```json
{
  "totalEvents": 3,
  "countBySeverity": { "INFO": 1, "LOW": 1, "MEDIUM": 0, "HIGH": 1, "CRITICAL": 0 },
  "countByStatus": { "UNRESOLVED": 3, "IN_PROGRESS": 0, "RESOLVED": 0 },
  "mostRecentEventTime": "2026-11-14T09:30:00"
}
```

Errors share one shape. `fieldErrors` is only there for validation failures.

```json
{
  "error": "Bad Request",
  "fieldErrors": {
    "password": "Needs to be at least 8 characters",
    "email": "Must be a valid email address"
  },
  "message": "Validation failed",
  "status": 400,
  "timestamp": "2026-11-16T23:04:19.9431058"
}
```

| Status | When |
|---|---|
| 400 | validation failed, the body couldn't be parsed, a query or path value has the wrong type, or `sort` names a field that isn't allowed |
| 401 | missing or invalid token, or a failed login. From a protected route it has no body |
| 404 | the event doesn't exist or belongs to someone else |
| 409 | username or email already taken |

## Design notes

- `PUT` and no `PATCH`. In a partial update, a field that was left out and a field set to null both
  arrive as null, so the server can't tell "leave it" from "clear it" without extra machinery.
- Events with no timestamp are left out of date filtered results and shown as "Unknown" in the
  table. Filling in the creation time would place the event at a time nobody observed it.
- Stats are counted in the database with `COUNT`, `GROUP BY`, and `MAX`, not by loading every row
  into Java.
- Tests run against PostgreSQL, not mocked repositories. The filter query was valid JPQL and still
  failed on Postgres with "could not determine data type of parameter" until the date parameters
  were cast. A mock would never have shown that.

## How this was built

Phase by phase against a written plan, one feature at a time: implement it, check what it actually
does against the rest of the system, commit it on its own. The history is that sequence. Each
commit is one decision and the message says which.

I had written Java across packages before but never inside a framework. The Spring work was
written against Spring's own reference documentation rather than from memory, and the links are
still in the files, next to the thing each one explains: the filter chain in `SecurityConfig`, the
`UserDetailsService`, the exception handler and the javadoc for each exception it maps, the
repository query methods, the transaction annotations, open-entity-manager-in-view in
`application.properties`, the actuator endpoints in the tests. The frontend does the same against
MDN, React Router and the Vite docs.

Claude Code was part of that loop, mostly for shaping the file layout and the phase plan. What it
produced I read, checked against the docs, and ran before committing. Some commits exist because
of that checking rather than in spite of it. `return 401 instead of 403 for unauthenticated
requests` came from running `security/auth_scan.py` and reading the status codes that came back;
the before and after are in `docs/img/`. `Protect signingKey from changing due to diff encoding
type when non-ascii chars are used` came from reading how the signing key gets derived and
noticing it depends on the platform's default charset.

## Run it locally

### With Docker Compose

Needs Docker. One image holds the API and the built React UI, and Compose starts it next to
PostgreSQL.

```bash
cp .env.example .env    # then set DB_PASSWORD, and JWT_SECRET to 32+ characters
docker compose up --build
```

Open http://localhost:8080, register an account, and log in. Compose refuses to start until both
values are set, and the app waits for PostgreSQL to accept connections before it starts. The
database publishes no host port, so only the app container can reach it.

### Without Docker

Needs Java 21, Node 20.19+ or 22.12+, and PostgreSQL. Maven comes with the wrapper.

1. Create the database. The app connects to `app_db` as `app_user` on `localhost:5432`.

   ```sql
   CREATE USER app_user WITH PASSWORD 'pick-a-password';
   CREATE DATABASE app_db OWNER app_user;
   ```

   Or start PostgreSQL in a container, which creates both:

   ```bash
   docker run -d --name event-db -p 5432:5432 -e POSTGRES_DB=app_db -e POSTGRES_USER=app_user -e POSTGRES_PASSWORD=pick-a-password postgres:18
   ```

2. Set the two values the app reads from the environment. `JWT_SECRET` is the signing key and the
   app won't start if it is shorter than 32 characters.

   ```bash
   export DB_PASSWORD=pick-a-password
   export JWT_SECRET=any-string-of-at-least-32-characters
   ```

   In PowerShell that is `$env:DB_PASSWORD = "pick-a-password"`, and the same for `JWT_SECRET`.

3. Start the API on port 8080. Hibernate creates the tables on first start.

   ```bash
   ./mvnw spring-boot:run
   ```

4. Start the dashboard on port 5173. Vite proxies the API calls to port 8080.

   ```bash
   cd frontend
   npm install
   npm run dev
   ```

Open http://localhost:5173, register an account, and log in.

## Tests

```bash
./mvnw test
```

Needs PostgreSQL on `localhost:5432` as in the setup without Docker, and `DB_PASSWORD`. The
Compose database publishes no host port, so the tests can't reach it. These are integration tests. Each
request goes through the real Spring Security filter chain and real SQL, inside a transaction that
is rolled back afterwards.

What they cover:

- register, login, duplicate username, short password, and the same response for a wrong password
  or an unknown username
- protected routes with no token, a tampered signature, and a valid token
- create, read, update, and delete as the owner
- 404 for another user on read, update, and delete, with the record left unchanged
- the severity filter, date range boundaries to the second, events with no timestamp
- stats count only the caller's events, and a deleted event drops out of them
- malformed JSON, unknown enum values, a date with no time, and a non numeric id return 400
- a sort field outside the allowlist returns 400, including a path into the joined user
- an update with no `incidentStatus` returns 400 and leaves the record unchanged
- unknown paths return 404
- the dashboard route loads without a token, the api behind it still needs one
- `/actuator/health` is public and no other actuator endpoint is exposed

`.github/workflows/ci.yml` runs `./mvnw verify` on every push and on pull requests into main. The
job starts a `postgres:18` service container, so CI tests against the same database engine as a
local run.

`security/auth_scan.py` covers what the JUnit tests can't: forged and malformed tokens sent over
real HTTP. See [security/README.md](security/README.md).

## Project layout

```text
src/main/java/com/alden/logmonitoringapp/
  config/        security filter chain, password encoder
  controller/    http layer
  dto/           request and response shapes
  entity/        User, Event
  exception/     one handler that turns exceptions into the error JSON
  repository/    Spring Data repositories, owner scoped queries
  security/      jwt filter, token service, current user lookup
  service/       business logic
src/test/        integration tests
frontend/        React dashboard, see frontend/README.md
security/        auth_scan.py
Dockerfile       multi-stage build: React bundle, Maven jar, JRE runtime as a non-root user
docker-compose.yml  the app and PostgreSQL
```

## Status

Working: the API, the dashboard, the test suite, the CI workflow, the health endpoint, and the
Docker setup. Spring Boot serves the built frontend from a multi-stage image, so the UI and the
API run in one container at one URL, and Docker Compose runs it next to PostgreSQL.

Not deployed to a cloud, by choice. An AWS version was priced and dropped for a project whose
default state is torn down; the numbers are in `docs/archive/stage-5-aws-ecs.md`.
