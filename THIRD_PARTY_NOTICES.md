# Third-party notices

## mutation-testing-elements

The HTML report embeds `mutation-test-elements.js` from version 3.9.0 of the `mutation-testing-elements` package.
The Stryker Mutator project publishes the package at <https://github.com/stryker-mutator/mutation-testing-elements>.
The file is unmodified, and its SHA-256 digest is `751fb010242b0b44e32d84fe7fe0b9ff1da182823b94f59f5c52b001fcfc163b`.
The Apache License 2.0 covers the file, and `lib/Test/Mutation/Report/resources/mutation-test-elements.LICENSE` holds the license text.

## mutation-testing-report-schema

`xt/schema/mutation-testing-report-schema.json` is the report schema from version 3.9.0 of the same repository.
The file is unmodified, and its SHA-256 digest is `404575e9264686dbf85c399f6531fdb489bebc3146e7e1d793b8083bc6a041ae`.
The same license covers the file, and `xt/report-schema.t` checks the JSON report against it.

## SARIF schema

`xt/schema/sarif-schema-2.1.0.json` is the JSON schema of the Static Analysis Results Interchange Format 2.1.0 with Errata 01.
The file is unmodified, and its SHA-256 digest is `c3b4bb2d6093897483348925aaa73af03b3e3f4bd4ca38cef26dcb4212a2682e`.
Copyright © OASIS Open 2023.
All Rights Reserved.
The [notices of the standard](https://docs.oasis-open.org/sarif/sarif/v2.1.0/errata01/os/sarif-v2.1.0-errata01-os-complete.html) allow copies that assist in its implementation, and `xt/sarif-schema.t` checks the SARIF log against the schema.
