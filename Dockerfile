# ---------------------------------------------------------------------------
# Build stage: compile the Spring Boot jar (Java 8 / Maven, single module)
# ---------------------------------------------------------------------------
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace
COPY pom.xml .
RUN mvn dependency:go-offline
COPY src ./src
RUN mvn clean package -DskipTests

# ---------------------------------------------------------------------------
# Runtime stage: minimal JRE image, non-root user, graceful shutdown
# ---------------------------------------------------------------------------
FROM amazoncorretto:8

WORKDIR /app

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0" \
    TZ=UTC \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO

# Non-root user and writable report/backup directories (REPORT_BASE_PATH /
# BACKUP_PATH defaults; override via environment or ConfigMap)
RUN groupadd --system app && useradd --system --gid app --home-dir /app --shell /bin/false app \
    && mkdir -p /app/reports /app/backups/nightly \
    && chown -R app:app /app

COPY --from=builder --chown=app:app /workspace/target/resortsLite-1.0.0.jar app.jar

USER app
EXPOSE 8080

# exec replaces the shell so java receives SIGTERM directly
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
