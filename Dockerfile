# ---------------------------------------------------------------------------
# Build stage — Maven + JDK 8 (matches the project build: pom.xml, Java 8)
# ---------------------------------------------------------------------------
FROM maven:3.8.6-openjdk-8-slim AS build
WORKDIR /workspace

# Resolve dependencies first for layer caching
COPY pom.xml .
RUN mvn -B dependency:go-offline

# Compile and package the application (runnable spring-boot jar)
COPY src ./src
RUN mvn -B clean package -DskipTests

# ---------------------------------------------------------------------------
# Runtime stage — Amazon Corretto 8 on port 8080
# ---------------------------------------------------------------------------
FROM amazoncorretto:8
WORKDIR /app

# Non-root user
RUN groupadd --system appgroup && useradd --system --gid appgroup appuser

COPY --from=build /workspace/target/*.jar /app/app.jar
RUN chown -R appuser:appgroup /app
USER appuser

# Container-tuned JVM settings, charset, locale, Spring profile and logging
ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO

EXPOSE 8080

# exec keeps java as PID 1 so it receives the platform's SIGTERM
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
