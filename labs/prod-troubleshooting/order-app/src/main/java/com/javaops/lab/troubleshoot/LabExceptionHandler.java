package com.javaops.lab.troubleshoot;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataAccessResourceFailureException;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.CannotGetJdbcConnectionException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.sql.SQLTransientConnectionException;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.RejectedExecutionException;

@RestControllerAdvice
public class LabExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(LabExceptionHandler.class);

    @ExceptionHandler(RejectedExecutionException.class)
    public ResponseEntity<Map<String, Object>> rejected(RejectedExecutionException ex) {
        log.warn("RejectedExecutionException: {}", ex.toString());
        return body(503, "RejectedExecutionException", ex.getMessage());
    }

    @ExceptionHandler({CannotGetJdbcConnectionException.class, DataAccessResourceFailureException.class})
    public ResponseEntity<Map<String, Object>> pool(Exception ex) {
        log.warn("connection pool exhausted: {}", ex.toString());
        return body(503, "HikariPoolTimeout", rootMessage(ex));
    }

    @ExceptionHandler(SQLTransientConnectionException.class)
    public ResponseEntity<Map<String, Object>> sqlPool(SQLTransientConnectionException ex) {
        log.warn("SQLTransientConnectionException: {}", ex.toString());
        return body(503, "HikariPoolTimeout", ex.getMessage());
    }

    private static ResponseEntity<Map<String, Object>> body(int status, String error, String message) {
        Map<String, Object> map = new LinkedHashMap<>();
        map.put("error", error);
        map.put("message", message);
        return ResponseEntity.status(status).body(map);
    }

    private static String rootMessage(Throwable ex) {
        Throwable cur = ex;
        while (cur.getCause() != null && cur.getCause() != cur) {
            cur = cur.getCause();
        }
        return cur.getMessage() == null ? ex.toString() : cur.getMessage();
    }
}
