/**
 * Starts a metadata scan Batch for one Organization__c.
 */
public with sharing class MetadataScanService {
    public class ScanException extends Exception {
    }

    /**
     * Mark org In Progress and enqueue MetadataScanBatch (size 1 = one type per execute).
     *
     * @return Async Apex job Id
     */
    public static Id startScan(Id organizationRecordId) {
        if (organizationRecordId == null) {
            throw new ScanException('Organization is required');
        }

        Organization__c orgRecord = [
            SELECT Id, Organization_Id__c, Status__c, Async_Job_Id__c
            FROM Organization__c
            WHERE Id = :organizationRecordId
            LIMIT 1
        ];

        if (String.isBlank(orgRecord.Organization_Id__c)) {
            throw new ScanException('Organization Id is missing. Reconnect the org.');
        }

        Integer enabledCount = [
            SELECT COUNT()
            FROM Metadata_Type__c
            WHERE Organization__c = :organizationRecordId AND Is_Enabled__c = TRUE
        ];
        if (enabledCount == 0) {
            throw new ScanException('No tracked metadata types. Enable types before scanning.');
        }

        orgRecord.Status__c = 'In Progress';
        orgRecord.Last_Scan_Started__c = System.now();
        orgRecord.Last_Scan_Finished__c = null;
        orgRecord.Last_Scan_Error__c = null;
        orgRecord.Last_Scan_Summary__c = null;
        orgRecord.Last_Scan_Status__c = null;
        update orgRecord;

        // Batch starts after this transaction commits
        Id jobId = Database.executeBatch(new MetadataScanBatch(organizationRecordId), 1);
        orgRecord.Async_Job_Id__c = String.valueOf(jobId);
        update orgRecord;

        return jobId;
    }
}
