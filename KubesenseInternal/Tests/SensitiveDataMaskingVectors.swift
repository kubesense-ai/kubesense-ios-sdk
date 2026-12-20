/*
 * Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
 * This product includes software developed at Datadog (https://www.datadoghq.com/).
 * Kubesense addition to the fork of dd-sdk-ios, see docs/UPSTREAM_SYNC.md.
 */

// The cross-SDK sensitive data masking test vectors, generated from the Kubesense browser SDK
// (`packages/core/src/domain/sensitiveDataMasking/sensitiveDataMasking.vectors.json`) and copied here
// verbatim, so that every SDK asserts the same cases. Do not edit by hand: copy the file again.
//
// `options` is `null` for "option not set"; `patterns` entries are `{ "regex": "..." }` or `{ "text": "..." }`.
let sensitiveDataMaskingVectorsJSON = #"""
[
  {
    "name": "email default",
    "options": null,
    "input": "Contact john.doe+tag@acme.co.uk today",
    "redacted": "Contact [REDACTED:email] today",
    "censored": "Contact xxxxxxxxxxxxxxxxxxxxxxx today"
  },
  {
    "name": "email percent-encoded",
    "options": null,
    "input": "/users?email=john%40acme.com&x=1",
    "redacted": "/users?email=[REDACTED:email]&x=1",
    "censored": "/users?email=xxxxxxxxxxxxxxx&x=1"
  },
  {
    "name": "email upper case",
    "options": null,
    "input": "JOHN@ACME.COM",
    "redacted": "[REDACTED:email]",
    "censored": "xxxxxxxxxxxxx"
  },
  {
    "name": "email image density suffix",
    "options": null,
    "input": "/img/logo@2x.png 2x, bg@3X.webp, icon@1.5x.png, logo%402x.png?v=1",
    "redacted": "/img/logo@2x.png 2x, bg@3X.webp, icon@1.5x.png, logo%402x.png?v=1",
    "censored": "/img/logo@2x.png 2x, bg@3X.webp, icon@1.5x.png, logo%402x.png?v=1"
  },
  {
    "name": "email domain starting with a density-like label",
    "options": null,
    "input": "mail jo@2x.acme.com or jo@2xample.com",
    "redacted": "mail [REDACTED:email] or [REDACTED:email]",
    "censored": "mail xxxxxxxxxxxxxx or xxxxxxxxxxxxxx"
  },
  {
    "name": "card plain",
    "options": null,
    "input": "card 4111111111111111 ok",
    "redacted": "card [REDACTED:credit-card] ok",
    "censored": "card xxxxxxxxxxxxxxxx ok"
  },
  {
    "name": "card spaced",
    "options": null,
    "input": "card 4111 1111 1111 1111 ok",
    "redacted": "card [REDACTED:credit-card] ok",
    "censored": "card xxxx xxxx xxxx xxxx ok"
  },
  {
    "name": "card dashed",
    "options": null,
    "input": "5500-0000-0000-0004",
    "redacted": "[REDACTED:credit-card]",
    "censored": "xxxxxxxxxxxxxxxxxxx"
  },
  {
    "name": "card amex",
    "options": null,
    "input": "amex 3782 822463 10005",
    "redacted": "amex [REDACTED:credit-card]",
    "censored": "amex xxxx xxxxxx xxxxx"
  },
  {
    "name": "card failing luhn",
    "options": null,
    "input": "4111111111111112",
    "redacted": "4111111111111112",
    "censored": "4111111111111112"
  },
  {
    "name": "card mixed separators",
    "options": null,
    "input": "4111 1111-1111 1111",
    "redacted": "4111 1111-1111 1111",
    "censored": "4111 1111-1111 1111"
  },
  {
    "name": "card followed by digits",
    "options": null,
    "input": "4111 1111 1111 1111 2024",
    "redacted": "[REDACTED:credit-card] 2024",
    "censored": "xxxx xxxx xxxx xxxx 2024"
  },
  {
    "name": "order id not a card",
    "options": null,
    "input": "order 1234567890123",
    "redacted": "order 1234567890123",
    "censored": "order 1234567890123"
  },
  {
    "name": "phone off by default",
    "options": null,
    "input": "call +44 20 7946 0958",
    "redacted": "call +44 20 7946 0958",
    "censored": "call +44 20 7946 0958"
  },
  {
    "name": "phone international",
    "options": {
      "detectors": [
        "phone"
      ]
    },
    "input": "call +44 20 7946 0958 now",
    "redacted": "call [REDACTED:phone] now",
    "censored": "call xxx xx xxxx xxxx now"
  },
  {
    "name": "phone north american",
    "options": {
      "detectors": [
        "phone"
      ]
    },
    "input": "call (555) 123-4567",
    "redacted": "call [REDACTED:phone]",
    "censored": "call xxxxx xxxxxxxx"
  },
  {
    "name": "phone too short",
    "options": {
      "detectors": [
        "phone"
      ]
    },
    "input": "+1 234",
    "redacted": "+1 234",
    "censored": "+1 234"
  },
  {
    "name": "ssn",
    "options": {
      "detectors": [
        "us-ssn"
      ]
    },
    "input": "SSN 123-45-6789",
    "redacted": "SSN [REDACTED:us-ssn]",
    "censored": "SSN xxxxxxxxxxx"
  },
  {
    "name": "ssn invalid area",
    "options": {
      "detectors": [
        "us-ssn"
      ]
    },
    "input": "000-12-3456 666-12-3456",
    "redacted": "000-12-3456 666-12-3456",
    "censored": "000-12-3456 666-12-3456"
  },
  {
    "name": "iban",
    "options": {
      "detectors": [
        "iban"
      ]
    },
    "input": "IBAN GB82 WEST 1234 5698 7654 32",
    "redacted": "IBAN [REDACTED:iban]",
    "censored": "IBAN xxxx xxxx xxxx xxxx xxxx xx"
  },
  {
    "name": "iban compact",
    "options": {
      "detectors": [
        "iban"
      ]
    },
    "input": "DE89370400440532013000",
    "redacted": "[REDACTED:iban]",
    "censored": "xxxxxxxxxxxxxxxxxxxxxx"
  },
  {
    "name": "iban bad checksum",
    "options": {
      "detectors": [
        "iban"
      ]
    },
    "input": "GB82WEST12345698765433",
    "redacted": "GB82WEST12345698765433",
    "censored": "GB82WEST12345698765433"
  },
  {
    "name": "ipv4",
    "options": {
      "detectors": [
        "ip-address"
      ]
    },
    "input": "from 192.168.1.20 and 256.1.1.1",
    "redacted": "from [REDACTED:ip-address] and 256.1.1.1",
    "censored": "from xxxxxxxxxxxx and 256.1.1.1"
  },
  {
    "name": "aadhaar",
    "options": {
      "detectors": [
        "in-aadhaar"
      ]
    },
    "input": "Aadhaar 2341 2341 2346",
    "redacted": "Aadhaar [REDACTED:in-aadhaar]",
    "censored": "Aadhaar xxxx xxxx xxxx"
  },
  {
    "name": "aadhaar bad checksum",
    "options": {
      "detectors": [
        "in-aadhaar"
      ]
    },
    "input": "2341 2341 2345",
    "redacted": "2341 2341 2345",
    "censored": "2341 2341 2345"
  },
  {
    "name": "pan",
    "options": {
      "detectors": [
        "in-pan"
      ]
    },
    "input": "PAN ABCPE1234F",
    "redacted": "PAN [REDACTED:in-pan]",
    "censored": "PAN xxxxxxxxxx"
  },
  {
    "name": "pan wrong holder type",
    "options": {
      "detectors": [
        "in-pan"
      ]
    },
    "input": "ABCXE1234F",
    "redacted": "ABCXE1234F",
    "censored": "ABCXE1234F"
  },
  {
    "name": "all detectors",
    "options": {
      "detectors": "all"
    },
    "input": "a@b.io 4111111111111111 +44 20 7946 0958 123-45-6789 10.0.0.1 ABCPE1234F",
    "redacted": "[REDACTED:email] [REDACTED:credit-card] [REDACTED:phone] [REDACTED:us-ssn] [REDACTED:ip-address] [REDACTED:in-pan]",
    "censored": "xxxxxx xxxxxxxxxxxxxxxx xxx xx xxxx xxxx xxxxxxxxxxx xxxxxxxx xxxxxxxxxx"
  },
  {
    "name": "detectors empty",
    "options": {
      "detectors": []
    },
    "input": "a@b.io 4111111111111111",
    "redacted": "a@b.io 4111111111111111",
    "censored": "a@b.io 4111111111111111"
  },
  {
    "name": "unknown detector ignored",
    "options": {
      "detectors": [
        "nope",
        "email"
      ]
    },
    "input": "a@b.io 4111111111111111",
    "redacted": "[REDACTED:email] 4111111111111111",
    "censored": "xxxxxx 4111111111111111"
  },
  {
    "name": "custom string case-insensitive",
    "options": {
      "detectors": [],
      "patterns": [
        {
          "text": "acme corp"
        }
      ]
    },
    "input": "Welcome to ACME Corp, acme corp!",
    "redacted": "Welcome to [REDACTED], [REDACTED]!",
    "censored": "Welcome to xxxx xxxx, xxxx xxxx!"
  },
  {
    "name": "custom string with regex chars",
    "options": {
      "detectors": [],
      "patterns": [
        {
          "text": "a.b*c"
        }
      ]
    },
    "input": "a.b*c axbbc",
    "redacted": "[REDACTED] axbbc",
    "censored": "xxxxx axbbc"
  },
  {
    "name": "custom regex",
    "options": {
      "patterns": [
        {
          "regex": "ACC-\\d{8}"
        }
      ]
    },
    "input": "account ACC-12345678 of a@b.io",
    "redacted": "account [REDACTED] of [REDACTED:email]",
    "censored": "account xxxxxxxxxxxx of xxxxxx"
  },
  {
    "name": "custom runs before built-ins",
    "options": {
      "patterns": [
        {
          "regex": "user-\\S+"
        }
      ]
    },
    "input": "user-a@b.io",
    "redacted": "[REDACTED]",
    "censored": "xxxxxxxxxxx"
  },
  {
    "name": "empty text",
    "options": null,
    "input": "",
    "redacted": "",
    "censored": ""
  },
  {
    "name": "no sensitive data",
    "options": null,
    "input": "Hello world 2024",
    "redacted": "Hello world 2024",
    "censored": "Hello world 2024"
  }
]
"""#
