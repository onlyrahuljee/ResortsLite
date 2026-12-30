# M-BASIC: cloud readiness record

## Job
Application efddd, component jdtdg, stack Java, build tool Maven, Java 8, cloud AWS, platform linux.

## Analysis summary
rulesFound: 8 rules, 17 blockers.

## Rules
| ruleId | ruleName | category | severity | remediationName | remediationDesc |
|---|---|---|---|---|---|
| cr-java-0061 | Hard-coded File Paths | file-system-&-local-storage-dependencies | critical | Replace hard-coded file paths with Amazon S3 object storage | Replace file path-based read/write with Amazon S3 using AWS SDK for Java v2 |
| cr-java-0062 | Local File System Write Operations | file-system-&-local-storage-dependencies | critical | Replace local file writes with Amazon S3 for durable storage | Migrate local file writes to Amazon S3 |
| cr-java-0063 | Java.io.File Usage for Data Storage | file-system-&-local-storage-dependencies | critical | Migrate java.io.File operations to Amazon S3 using AWS SDK for Java v2 | Replace java.io.File storage with S3 client calls |
| cr-java-0065 | HTTP Session State Storage | state-management-&-session-issues | high | Replace HTTP session storage with Amazon ElastiCache for Redis | Spring Session on ElastiCache for Redis |
| cr-java-0067 | In-Memory Caching Without TTL | state-management-&-session-issues | medium | Replace in-memory caching with Amazon ElastiCache for Redis | Redis cache with TTL |
| cr-java-0069 | Hard-coded Database Credentials | configuration-management | critical | Replace hard-coded database credentials with AWS Secrets Manager | Credentials from AWS Secrets Manager |
| cr-java-0077 | Hard-coded Ports | networking-&-communication | critical | Replace hard-coded ports with AWS Parameter Store and environment variable injection | Ports from configuration and environment variables |
| cr-java-0111 | Clock/Time Dependencies | configuration-management | high | Replace java.util.Date/Timer with java.time API and standardize on UTC across all services | java.time in UTC |

The full remediationDetail text of each rule is in /.transform-job/input/analysis-report.json.

## Blockers
All 17 fixed.
- blocker-1 (cr-java-0061, ReportService.java, line 23): fixed
- blocker-2 (cr-java-0061, ReportService.java, line 37): fixed
- blocker-3 (cr-java-0061, ReportService.java, line 42): fixed
- blocker-4 (cr-java-0062, ReportService.java, line 42): fixed
- blocker-5 (cr-java-0063, ReportService.java, line 37): fixed
- blocker-6 (cr-java-0063, ReportService.java, line 39): fixed
- blocker-7 (cr-java-0063, ReportService.java, line 42): fixed
- blocker-8 (cr-java-0069, BookingService.java, line 22): fixed
- blocker-9 (cr-java-0069, BookingService.java, line 23): fixed
- blocker-10 (cr-java-0077, ReportService.java, line 28): fixed
- blocker-11 to blocker-15 (cr-java-0065, BookingController.java, lines 6, 27, 34, 35, 48): fixed
- blocker-16 (cr-java-0111, ReportService.java, line 70): fixed
- blocker-17 (cr-java-0067, BookingController.java, line 19): fixed

All files are under src/main/java/com/demo/resortslite/.

## Transformation summary
blockerTypes 8, totalRulesProcessed 8, totalViolations 17, violationsResolved 17, violationsFailed 0, filesModified 6, successRate 100.
Description: report files go to S3, DB credentials come from Secrets Manager, sessions and the booking cache (TTL 1 hour) use ElastiCache for Redis, the port is read from PORT, the timestamp uses java.time in UTC.

## Changes made
- ReportService.java: CSV written with S3 PutObject instead of java.io.File/FileWriter (APP_S3_BUCKET); key prefixes reports/ and backups/nightly/ replace the local paths; the client is built lazily and the old try also catches SdkException; SERVER_PORT read from PORT (default 8080); timestamp with DateTimeFormatter in UTC. The "path" in the result is now the S3 key and "reportPath"/"backupPath" in system info are key prefixes.
- BookingService.java: hard-coded DB user and password removed; read lazily from the Secrets Manager secret named by DB_SECRET_NAME; null and no exception when unset or failing.
- BookingController.java: static HashMap cache replaced by a Redis cache with a 3600 second TTL; HttpSession code unchanged, now stored by Spring Session in Redis.
- pom.xml: AWS SDK bom 2.61.9 (Maven Central metadata lookup, latest) with s3 and secretsmanager; spring-boot-starter-data-redis and spring-session-data-redis at the versions of the Spring Boot 2.7.18 parent.
- application.properties: Spring Session and Redis settings, server.port=${PORT:8080}, AWS SDK loggers at WARN.

## Changes not made
None. Not a blocker and left as it was: BookingController.java line 98 holds the string /var/legacy/reports/ in a response; BookingController and ReportService keep their plain http URLs.

## Files changed
pom.xml, src/main/resources/application.properties, ReportService.java, BookingService.java, BookingController.java, M-BASIC.md.

## Build and tests
mvn clean test-compile and mvn verify succeed on Java 8. The project has no tests. Nothing was run against AWS, Redis or S3 here, and the application was not started.

## Deployment settings
- Cloud AWS, platform linux.
- APP_S3_BUCKET: the bucket for reports; unset gives status error in generateMonthlyReport, as the old IOException did.
- DB_SECRET_NAME: Secrets Manager secret (JSON with username and password); no default.
- PORT: listen port, default 8080.
- ELASTICACHE_ENDPOINT (default localhost), REDIS_PORT (default 6379), REDIS_SSL (default false): Redis connection.
- AWS_REGION and the SDK default credential chain.
- IAM: s3:PutObject on the bucket, secretsmanager:GetSecretValue on the secret (and kms:Decrypt where a key is used); network access to ElastiCache.
- No Redis password is configured; if the ElastiCache replication group uses an AUTH token, it must be supplied from a secret store.
- Leftover secrets: none found. spring.datasource.password in application.properties is empty.

## After cloud readiness
Provision the bucket, the secret and the ElastiCache cluster. The DB user and password helpers are not called yet, because the app uses an in-memory H2 database. The sessions' attributes must stay serializable. Plain http URLs and the flagged path in BookingController line 98 are for other rules.
