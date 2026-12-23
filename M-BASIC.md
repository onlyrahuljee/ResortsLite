# M-BASIC: cloud readiness record

## Job
Application mbasicf, component mbasicf, stack Java, build tool Maven, Java 8, cloud AWS, platform linux.

## Analysis summary
rulesFound: 2 rules, 5 blockers.

## Rules
- cr-java-0063 "Java.io.File Usage for Data Storage", category file-system-&-local-storage-dependencies, severity critical. Remediation: "Migrate java.io.File operations to Amazon S3 using AWS SDK for Java v2". Desc: replace all java.io.File-based persistent storage operations with Amazon S3 client calls. Detail: add the AWS SDK v2 S3 dependency, replace file writes, reads, existence checks and deletes with PutObject, GetObject, HeadObject and DeleteObject, bucket from an environment variable, IAM permissions on the task role.
- cr-java-0065 "HTTP Session State Storage", category state-management-&-session-issues, severity high. Remediation: "Replace HTTP session storage with Amazon ElastiCache for Redis". Desc: migrate all HTTP session state to ElastiCache for Redis using Spring Session. Detail: add Spring Session Redis and Lettuce, configure the session store and the endpoint through environment variables, keep HttpSession code unchanged, keep session objects Serializable.

## Blockers
- blocker-1, cr-java-0063, src/main/java/com/demo/resortslite/ReportService.java, line 37: fixed
- blocker-2, cr-java-0063, src/main/java/com/demo/resortslite/ReportService.java, line 39: fixed
- blocker-3, cr-java-0063, src/main/java/com/demo/resortslite/ReportService.java, line 42: fixed
- blocker-4, cr-java-0065, src/main/java/com/demo/resortslite/BookingController.java, line 34: fixed
- blocker-5, cr-java-0065, src/main/java/com/demo/resortslite/BookingController.java, line 35: fixed

## Transformation summary
blockerTypes 2, totalRulesProcessed 2, totalViolations 5, violationsResolved 5, violationsFailed 0, filesModified 4, successRate 100.
Description: ReportService writes its CSV report to Amazon S3 instead of the local disk; HTTP sessions are stored in ElastiCache for Redis through Spring Session.

## Changes made
- ReportService.java (blockers 1-3): java.io.File, mkdirs and FileWriter replaced by an in-memory CSV (same content) sent with S3 PutObject to key `reports/<file name>`. The bucket comes from APP_S3_BUCKET, read inside the old try. The S3Client is created lazily with S3Client.create() and closed on shutdown. An unset bucket throws IOException, and SdkException is caught beside IOException; both go to the old catch (status "error"). The result's "path" is now the s3:// URI of the object.
- BookingController.java (blockers 4-5): HttpSession code left as it is; the session store is externalised by configuration (see application.properties). The code itself is not changed.
- pom.xml: software.amazon.awssdk:s3 through software.amazon.awssdk:bom 2.61.6 (latest in the Maven Central metadata lookup); spring-boot-starter-data-redis and spring-session-data-redis, versions managed by the Spring Boot 2.7.18 parent.
- application.properties: spring.session.* and spring.redis.* keys bound to ELASTICACHE_ENDPOINT, ELASTICACHE_PORT, REDIS_PASSWORD and REDIS_SSL_ENABLED, with configure-action=none; AWS SDK and Apache HTTP wire loggers at WARN.

## Changes not made
None.

## Files changed
- pom.xml
- src/main/java/com/demo/resortslite/ReportService.java
- src/main/resources/application.properties
- M-BASIC.md

## Build and tests
mvn clean test-compile and mvn verify succeed. The project has no tests. Nothing was run against S3 or Redis here (not run here); the application was not started.

## Deployment settings
- Cloud AWS, platform linux.
- APP_S3_BUCKET: bucket for reports (no default; unset gives status "error" as a failed write did before).
- ELASTICACHE_ENDPOINT (default localhost), ELASTICACHE_PORT (default 6379), REDIS_PASSWORD (empty default), REDIS_SSL_ENABLED (default false; set true for ElastiCache with in-transit encryption).
- AWS_REGION and credentials come from the SDK default chain (instance or task role).
- IAM prerequisite: s3:PutObject on the reports bucket under reports/*. ElastiCache must be reachable from the application's network.
- Leftover plaintext credentials (not named by a blocker, left as they are): src/main/java/com/demo/resortslite/BookingService.java lines 22-23.

## After cloud readiness
- Create the S3 bucket and the ElastiCache cluster, and grant the IAM permission.
- BookingController still keeps an in-memory static bookingCache (not part of these blockers).
