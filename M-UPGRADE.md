# M-UPGRADE: Resortlight

## Job
- Application: Resortlight, component Resortlight, stack Java, build tool Maven
- Current version: Java 1.8 (Spring Boot 2.7.18)
- Target version: Java 25

## Analysis summary
- Total issues 3 (critical 1, high 1, medium 1, low 0)
- Estimated effort 3-6 hours, complexity Moderate, deprecated APIs found 0, breaking changes 3, compatibility score 70

## Analysis issues
| id | severity | category | title | file | line | description | remediation |
|---|---|---|---|---|---|---|---|
| issue-1 | critical | framework-compatibility | Spring Boot 2.7.18 cannot run on Java 25 | pom.xml | 11 | Spring Framework 5.3 cannot read or run Java 25 class files. | Move spring-boot-starter-parent to 3.5.x. |
| issue-2 | high | jakarta-migration | javax.servlet import must become jakarta.servlet | src/main/java/com/demo/resortslite/BookingController.java | 6 | javax.servlet.http.HttpSession is not on the Boot 3 classpath. | Import jakarta.servlet.http.HttpSession. |
| issue-3 | medium | build-configuration | java.version 1.8 is below the level Boot 3.5 requires | pom.xml | 21 | Build compiles for Java 1.8. | Set java.version to 25. |

## Dependencies
- Incompatible: spring-boot-starter-parent 2.7.18 -> 3.5.x
- Upgradeable: log4j-core 2.14.1 -> 2.24.x (Log4Shell CVE-2021-44228); commons-collections 3.2.1 -> 3.2.2 (deserialization CVE); h2 managed by the Boot parent (no separate change)
- Build tool: Maven (no wrapper), recommended 3.9.x; the parent and java.version were the compatibility issues

## Transformation summary
- updatesCompleted 5, updatesFailed 0, filesModified 3, successRate 100
- Spring Boot parent moved to 3.5.16, java.version set to 25, javax.servlet import changed to jakarta.servlet, log4j-core and commons-collections raised for their CVEs.

## Changes made
- Spring Boot parent 2.7.18 -> 3.5.16 (pom.xml line 11; issue-1): `<version>2.7.18</version>` -> `<version>3.5.16</version>`. Critical, framework-compatibility.
- java.version 1.8 -> 25 (pom.xml line 21; issue-3): `<java.version>1.8</java.version>` -> `<java.version>25</java.version>`. Medium, build-configuration.
- BookingController import (line 6; issue-2): `import javax.servlet.http.HttpSession;` -> `import jakarta.servlet.http.HttpSession;`. High, jakarta-migration.
- log4j-core 2.14.1 -> 2.24.3 (pom.xml line 37; CVE-2021-44228). High, security. No source change needed.
- commons-collections 3.2.1 -> 3.2.2 (pom.xml line 43; CVE-2015-6420 deserialization). High, security. No source change needed.

## Changes not made
None.

## Files changed
- pom.xml
- src/main/java/com/demo/resortslite/BookingController.java
- M-UPGRADE.md

## Build, tests and target
- `mvn -B -U clean test-compile` compiled with release 25: success. `mvn -B -fae verify`: success; the project has no tests ("No tests to run").
- check_target: 4 classes read, none older than Java 25.
- The application was not started (and no database was added); runtime behaviour on Boot 3.5 (the H2 console, the HTTP session use) is not run here.
- README.md still describes the old Java 8 / Boot 2.7 setup; it is documentation and was not changed.

## After the upgrade
- Spring Boot 2 to 3 migration: javax.servlet became jakarta.servlet (the only javax import in the code). Spring Security is not used.
- Run the application on JDK 25 and check the booking endpoints and the H2 console (H2 is now managed by Boot 3.5).
- log4j-core is pinned at 2.24.3, the version the Boot 3.5 BOM manages; drop the explicit version if you want the BOM to control it.
