# M-UPGRADE — ResortsLite: Java 8 → Java 25 (Spring Boot 2.7.18 → 3.5.16)

## Job

- **Application:** ResortsLite (com.demo:resortsLite 1.0.0)
- **Component:** upgrade
- **Stack:** Java, Spring Boot (Maven)
- **Current version:** Java 1.8 / Spring Boot 2.7.18
- **Target version:** Java 25 (Spring Boot 3.5.x / Spring Framework 6.2 / Tomcat 10.1)

## Analysis summary

- totalIssues: 2 (2 critical: issue-1 framework-compatibility, issue-2 removed-apis); 0 high/medium/low
- deprecatedApisFound: 0; breakingChanges: 2; estimatedEffort: 10–20 hours; upgradeComplexity: Moderate; compatibilityScore: 20
- recommendations: 6 (fix issue-1/issue-2 first; raise java.version; drop log4j-core 2.14.1 and commons-collections 3.2.1 pins — CVE-2021-44228 / CVE-2015-6420; make report writer and hash call explicit about charset — hardening, not blocker; re-verify application.properties under Boot 3.5 / H2 2.x; legacy smells out of scope)
- build tool: Maven, spring-boot-starter-parent 2.7.18; maven-compiler-plugin 3.8.1 and maven-surefire-plugin 2.22.2 (managed); java.version 1.8; spring-boot-maven-plugin 2.7.18 (managed)

## Analysis issues

| id | severity | category | title | filePath | line | description | remediation |
|---|---|---|---|---|---|---|---|
| issue-1 | critical | framework-compatibility | Spring Boot 2.7.18 / Spring Framework 5.3 cannot run on Java 25 | pom.xml | 11 | Boot 2.7 / Spring 5.3 class reader (ASM) is only supported through Java 21; on Java 22+ the app fails at start-up (ASM ClassReader failed to parse class file / Unsupported class file major version 69) and the Boot repackage step can fail the same way. | Move parent to Spring Boot 3.5.x (Spring Framework 6.2); set java.version to 25; keep spring-boot-maven-plugin managed by the new parent; apply the jakarta migration tracked in issue-2. |
| issue-2 | critical | removed-apis | javax.servlet.http.HttpSession import — jakarta.servlet required by Spring Boot 3 | src/main/java/com/demo/resortslite/BookingController.java | 6 | Controller imports javax.servlet.http.HttpSession. Under Boot 3.x (Tomcat 10.1 / Servlet 6.0) the servlet API lives in jakarta.servlet; the javax package does not exist, so this import will not compile. | Change the import to jakarta.servlet.http.HttpSession (the only javax.* import in the codebase). |

## Dependencies

Incompatible: spring-boot-starter-parent 2.7.18 → 3.5.16 (newest release of the recommended 3.5.x line on Maven Central).

Upgradeable (dependencies.upgradeable):
- log4j-core 2.14.1 → managed by Spring Boot 3.5.16 (resolved 2.24.3); CVE-2021-44228 (Log4Shell) — explicit version pin removed, dependency kept and managed by the parent.
- commons-collections 3.2.1 → removed entirely; CVE-2015-6420 (RCE) — not referenced by any source file.
- h2 1.4.200 (Boot 2.7-managed) → 2.3.232 (managed by Spring Boot 3.5.16); in-memory URL, DB_CLOSE_DELAY=-1 and h2-console settings kept as-is (Boot 3.5 supports these properties).
- spring-boot-starter-web / spring-boot-starter-jdbc 2.7.18 → 3.5.16 (managed by the new parent; Tomcat 10.1 / Servlet 6 and Spring JDBC 6.x).
- spring-boot-maven-plugin 2.7.18 → 3.5.16 (managed by the new parent).
- maven-compiler-plugin 3.8.1 → 3.14.1 (managed by Spring Boot 3.5.16); maven-surefire-plugin 2.22.2 → 3.5.6 (managed by Spring Boot 3.5.16).

## Transformation summary

- updatesCompleted: 6 (parent bump, java.version, dropped the 2 CVE pins, jakarta.servlet import, README stack references)
- updatesFailed: 1 (charset-hardening recommendation — not a CVE-named recommendation, not applied)
- filesModified: 4 (pom.xml, README.md, BookingController.java, M-UPGRADE.md)
- successRate: 86
- description: Moved the parent to Spring Boot 3.5.16 (newest 3.5.x on Maven Central) and java.version from 1.8 to 25, migrated the single javax.servlet import to jakarta.servlet, and dropped the CVE-affected log4j-core pin (now managed at 2.24.3) and the unused commons-collections dependency entirely.

## Changes made

1. pom.xml — parent 2.7.18 → 3.5.16; java.version 1.8 → 25; description Java 25 / Spring Boot 3.5.x (issue-1)
   - original: `<parent>…<version>2.7.18</version></parent>` + `<java.version>1.8</java.version>`
   - fixed: `<parent>…<version>3.5.16</version></parent>` + `<java.version>25</java.version>`
2. pom.xml — removed the log4j-core 2.14.1 pin (CVE-2021-44228); the dependency is kept and managed by Spring Boot 3.5.16 (resolved 2.24.3)
   - original: `<artifactId>log4j-core</artifactId><version>2.14.1</version>`
   - fixed: `<artifactId>log4j-core</artifactId>` (version managed by the parent)
3. pom.xml — removed commons-collections 3.2.1 (CVE-2015-6420), unused by any source file
   - original: `<groupId>commons-collections</groupId><artifactId>commons-collections</artifactId><version>3.2.1</version>`
   - fixed: dependency removed
4. BookingController.java (Line 6) — jakarta migration (issue-2)
   - original: `import javax.servlet.http.HttpSession;`
   - fixed: `import jakarta.servlet.http.HttpSession;`
5. README.md — updated the title and stack table from Java 1.8 / Spring Boot 2.7.18 / Spring MVC 5.3.x to Java 25 / Spring Boot 3.5.16 / Spring MVC 6.2.x (documentation consistency, keeps the upgrade honest)

## Changes not made

- Charset-explicitness for ReportService.java (new FileWriter(fullPath, StandardCharsets.UTF_8)) and BookingService.java (input.getBytes(StandardCharsets.UTF_8)): analysis recommendation, not CVE-named, not applied. The data is ASCII today; it is a hardening item, not an upgrade blocker.

## Files changed

- pom.xml (parent 3.5.16, java.version 25, log4j-core unpinned, commons-collections removed, description)
- README.md (title + tech-stack table)
- src/main/java/com/demo/resortslite/BookingController.java (jakarta.servlet import)
- M-UPGRADE.md (this file)

## Build, tests and target

- `mvn -B -U clean test-compile -Dmaven.test.skip=false` → BUILD SUCCESS (4 source files, `javac release 25`, maven-compiler-plugin 3.14.1)
- `mvn -B -fae verify` → BUILD SUCCESS (spring-boot repackage step ran on Java 25)
- No test classes exist in the project (src/test is absent) — nothing to test beyond compilation; the application was not started.
- `check_target` → 4 read, none older than Java 25 (all 4 compiled classes are Java 25)
- application.properties was left as-is (Boot 3.5 / H2 2.3.232 supports the URL, DB_CLOSE_DELAY=-1 and spring.h2.console.*); no startup or /h2-console verification was run — the application is intentionally not started here.

## After the upgrade: postTransformationGuidelines

- Verify startup (`mvn spring-boot:run`) and the endpoints (/api/bookings/create, /h2-console, /api/bookings/report/download) once on a real runtime; H2 2.x was selected by Boot 3.5.16 and the application.properties values were left unchanged and should be confirmed against H2 2.3.232 logs.
- The jakarta migration was applied where the framework required it: javax.servlet.http.HttpSession → jakarta.servlet.http.HttpSession (Tomcat 10.1 / Servlet 6.0).
- The log4j-core dependency remains declared but unpinned so Boot 3.5 manages it (2.24.3); commons-collections was removed entirely — if anything later depends on it, add the Boot-managed version back deliberately.
- Legacy patterns (SQL injection, hardcoded credentials/hostnames, MD5, session state, HTTP endpoints, absolute paths, fixed port, cyclomatic complexity, missing JavaDoc) were deliberately left untouched: out of scope for a Java-version upgrade. They should be handled in a separate legacy-cleanup project.
