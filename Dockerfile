# react bundle
FROM node:24-slim AS frontend
WORKDIR /frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci
COPY frontend/ ./
RUN npm run build

# jar, with the bundle copied in as static resources so spring serves the ui
FROM eclipse-temurin:21-jdk AS build
WORKDIR /build
COPY mvnw pom.xml ./
COPY .mvn .mvn
# deps get their own layer, redone only when pom.xml changes
RUN ./mvnw --batch-mode dependency:go-offline
COPY src src
COPY --from=frontend /frontend/dist src/main/resources/static
# tests need postgres, ci runs them
RUN ./mvnw --batch-mode package -DskipTests

# jre only, no compiler or source in the final image
# https://spring.io/guides/gs/spring-boot-docker
FROM eclipse-temurin:21-jre AS runtime
RUN addgroup --system spring && adduser --system --ingroup spring spring
USER spring:spring
COPY --from=build /build/target/*.jar /app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app.jar"]
