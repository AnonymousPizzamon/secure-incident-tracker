package com.alden.logmonitoringapp.exception;

// thrown for input spring converted fine but the api doesn't accept, like a sort field outside the allowlist
public class BadRequestException extends RuntimeException {
    public BadRequestException(String message) {
        super(message);
    }
}
