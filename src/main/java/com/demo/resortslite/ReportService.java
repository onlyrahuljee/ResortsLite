package com.demo.resortslite;

import org.springframework.stereotype.Service;
import software.amazon.awssdk.core.exception.SdkException;
import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;

import javax.annotation.PreDestroy;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.HashMap;
import java.util.Map;

@Service
public class ReportService {

    // Reports are kept in Amazon S3 under this key prefix; the bucket name comes from APP_S3_BUCKET.
    private static final String REPORT_BASE_PATH = "reports/";

    // Nightly backups use this S3 key prefix instead of a local Windows folder.
    private static final String BACKUP_PATH = "backups/nightly/";

    // The listen port comes from PORT (same default as before).
    private static final int SERVER_PORT = resolvePort();

    private static final DateTimeFormatter TIMESTAMP_FORMAT =
            DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss").withZone(ZoneOffset.UTC);

    // Built lazily on first use, never at class load.
    private S3Client s3Client;

    private static int resolvePort() {
        String value = System.getenv("PORT");
        if (value == null || value.trim().isEmpty()) {
            value = "8080";
        }
        try {
            return Integer.parseInt(value.trim());
        } catch (NumberFormatException e) {
            return 8080;
        }
    }

    private synchronized S3Client s3() {
        if (s3Client == null) {
            s3Client = S3Client.create();
        }
        return s3Client;
    }

    @PreDestroy
    public synchronized void close() {
        if (s3Client != null) {
            s3Client.close();
            s3Client = null;
        }
    }

    public Map<String, Object> generateMonthlyReport(String month, String year) {
        String fileName = "resort_report_" + month + "_" + year + ".csv";
        String fullPath = REPORT_BASE_PATH + fileName;

        Map<String, Object> result = new HashMap<>();

        try {
            String bucket = System.getenv("APP_S3_BUCKET");
            if (bucket == null || bucket.trim().isEmpty()) {
                throw new IllegalStateException("APP_S3_BUCKET is not set");
            }

            StringBuilder csv = new StringBuilder();
            csv.append("BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n");
            csv.append("BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n");
            csv.append("BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n");

            s3().putObject(PutObjectRequest.builder()
                    .bucket(bucket.trim())
                    .key(fullPath)
                    .contentType("text/csv")
                    .build(), RequestBody.fromString(csv.toString()));

            result.put("status", "generated");
            result.put("path", fullPath);
            result.put("serverPort", SERVER_PORT);

        } catch (SdkException | IllegalStateException e) {
            result.put("status", "error");
            result.put("message", e.getMessage());
        }

        return result;
    }

    // VIOLATION [Code Sustainability / Medium]: No JavaDoc or method documentation.
    // Missing documentation is flagged across all public methods in the codebase.
    // This increases onboarding time and transformation risk for automated tools.
    public String buildReportDownloadUrl(String reportName) { // doc-missing-001
        // VIOLATION cr-java-0088 [Cloud Compatibility / Mandatory]: Plain HTTP URL
        // hardcoded for report download. Cloud security standards enforce HTTPS.
        return "http://reports.resorts-internal.com:8080/download/" + reportName; // cr-java-0088
    }

    public Map<String, Object> getSystemInfo() { // doc-missing-001
        String timestamp = TIMESTAMP_FORMAT.format(Instant.now());
        Map<String, Object> info = new HashMap<>();
        info.put("reportPath", REPORT_BASE_PATH);
        info.put("backupPath", BACKUP_PATH);
        info.put("serverPort", SERVER_PORT);
        info.put("generatedAt", timestamp);
        return info;
    }
}
