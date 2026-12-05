package com.alden.logmonitoringapp.controller;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.stereotype.Controller;

// react router owns these paths. a refresh or a typed url still asks the server for them,
// so hand back index.html and let the bundle pick the page
@Controller
public class SpaController {

    // listed one by one, a catch-all would turn every unknown url into a 200
    // https://docs.spring.io/spring-framework/reference/web/webmvc/mvc-servlet/viewresolver.html#mvc-redirecting-forward-prefix
    @GetMapping({"/login", "/register", "/dashboard"})
    public String forwardToIndex() {
        return "forward:/index.html";
    }
}
