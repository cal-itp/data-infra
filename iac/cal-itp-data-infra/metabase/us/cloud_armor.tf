resource "google_compute_security_policy" "metabase" {
  name        = "metabase-armor"
  description = "Cloud Armor policy protecting Metabase Cloud Run (production); CRS 4.22 preconfigured WAF rules enforced (#5720)"

  rule {
    priority    = 500
    action      = "deny(403)"
    description = "Geo-restrict to US/CA/GB/NZ/AU/BR + EU-27"
    match {
      expr {
        expression = "!origin.region_code.matches('^US$|^CA$|^GB$|^NZ$|^AU$|^BR$|^AT$|^BE$|^BG$|^CY$|^CZ$|^DE$|^DK$|^EE$|^ES$|^FI$|^FR$|^GR$|^HR$|^HU$|^IE$|^IT$|^LT$|^LU$|^LV$|^MT$|^NL$|^PL$|^PT$|^RO$|^SE$|^SI$|^SK$')"
      }
    }
  }

  rule {
    priority    = 1000
    action      = "deny(403)"
    description = "OWASP SQLi"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('sqli-v422-stable', {'sensitivity': 1}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
  }

  rule {
    priority    = 1100
    action      = "deny(403)"
    description = "OWASP XSS"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('xss-v422-stable', {'sensitivity': 1}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
  }

  rule {
    priority    = 1200
    action      = "deny(403)"
    description = "OWASP RCE"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('rce-v422-stable', {'sensitivity': 1, 'opt_out_rule_ids': ['owasp-crs-v042200-id932330-rce']}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
    # Skip cookie values for RCE signatures. Other state sites set cookies on all of
    # .ca.gov (e.g. ftb.ca.gov's Akamai `_abck`, which contains `~-1~`), tripping
    # 932270/932330 and blocking users before Metabase loads (#5791). Low risk:
    # Metabase never executes cookie values; args, bodies and cookie names are
    # still inspected.
    preconfigured_waf_config {
      exclusion {
        target_rule_set = "rce-v422-stable"
        request_cookie {
          operator = "EQUALS_ANY"
        }
      }
    }
  }

  rule {
    priority    = 1300
    action      = "deny(403)"
    description = "OWASP local file inclusion"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('lfi-v422-stable', {'sensitivity': 2}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
  }

  rule {
    priority    = 1400
    action      = "deny(403)"
    description = "OWASP remote file inclusion"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('rfi-v422-stable', {'sensitivity': 1}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
  }

  rule {
    priority    = 1500
    action      = "deny(403)"
    description = "Scanner / bot signatures"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('scannerdetection-v422-stable', {'sensitivity': 1}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
  }

  rule {
    priority    = 1600
    action      = "deny(403)"
    description = "HTTP protocol attacks"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('protocolattack-v422-stable', {'sensitivity': 1}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
  }

  rule {
    priority    = 1700
    action      = "deny(403)"
    description = "Session fixation"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('sessionfixation-v422-stable', {'sensitivity': 1}) && !request.path.startsWith('/api/dataset') && !request.path.startsWith('/api/card') && !request.path.startsWith('/api/dashboard') && !request.path.matches('^/api/database/[0-9]+/autocomplete_suggestions$|^/api/database/[0-9]+/card_autocomplete_suggestions$')"
      }
    }
  }

  rule {
    priority    = 9000
    action      = "rate_based_ban"
    description = "Per-IP login rate limit (10/min then 10-min ban)"
    match {
      expr {
        # password-check is excluded: the new-password form calls it on every
        # keystroke (~5 per field), which used up the budget before the reset
        # was submitted (#5920). It only scores password strength, and rule
        # 9100 still throttles it.
        expression = "request.path.startsWith('/api/session') && request.path != '/api/session/password-check' && request.method == 'POST' && !inIpRange(origin.ip, '149.136.0.0/16')"
      }
    }
    rate_limit_options {
      conform_action   = "allow"
      exceed_action    = "deny(429)"
      enforce_on_key   = "IP"
      ban_duration_sec = 600
      rate_limit_threshold {
        count        = 10
        interval_sec = 60
      }
      ban_threshold {
        count        = 10
        interval_sec = 60
      }
    }
  }

  rule {
    priority    = 9100
    action      = "throttle"
    description = "Per-IP global throttle (1200/min)"
    match {
      expr {
        expression = "!inIpRange(origin.ip, '149.136.0.0/16')"
      }
    }
    rate_limit_options {
      conform_action = "allow"
      exceed_action  = "deny(429)"
      enforce_on_key = "IP"
      rate_limit_threshold {
        count        = 1200
        interval_sec = 60
      }
    }
  }

  rule {
    priority    = 2147483647
    action      = "allow"
    description = "Default allow"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }
}
