/**
 * Scans enabled metadata types for one Organization__c.
 * One type per execute (batch size 1). Stateful counters for the summary.
 * without sharing: system job must read/write components regardless of end-user sharing.
 */
public without sharing class MetadataScanBatch implements Database.Batchable<SObject>, Database.Stateful, Database.AllowsCallouts {
    private Id organizationRecordId;
    private String organizationSalesforceId;
    private Map<String, Integer> changeCountsByType = new Map<String, Integer>();
    private List<String> failedTypeErrors = new List<String>();
    private Boolean authFailed = false;
    private Integer successTypeCount = 0;
    private Integer failedTypeCount = 0;

    public MetadataScanBatch(Id organizationRecordId) {
        this.organizationRecordId = organizationRecordId;
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        Organization__c orgRecord = [
            SELECT Id, Organization_Id__c
            FROM Organization__c
            WHERE Id = :organizationRecordId
            LIMIT 1
        ];
        organizationSalesforceId = orgRecord.Organization_Id__c;

        // Do not select Organization__c (non-reparentable MD): updating that SObject fails on API 68+.
        return Database.getQueryLocator([
            SELECT Id, Name, Type__c, Is_Enabled__c
            FROM Metadata_Type__c
            WHERE Organization__c = :organizationRecordId
                AND Is_Enabled__c = TRUE
            ORDER BY Type__c ASC
        ]);
    }

    public void execute(Database.BatchableContext context, List<SObject> scope) {
        if (authFailed || scope.isEmpty()) {
            return;
        }

        Metadata_Type__c metadataType = (Metadata_Type__c) scope[0];
        try {
            Integer changes = scanOneType(metadataType);
            changeCountsByType.put(metadataType.Type__c, changes);
            successTypeCount++;
            markTypeScanResult(metadataType.Id, 'Success', null);
        } catch (Exception e) {
            failedTypeCount++;
            String message = e.getMessage();
            if (isAuthorizationError(e)) {
                authFailed = true;
                failedTypeErrors.add(metadataType.Type__c + ' — authorization error');
                markTypeScanResult(metadataType.Id, 'Failed', truncate(message, 32768));
                return;
            }

            // Type failed: do not touch its components
            failedTypeErrors.add(metadataType.Type__c + ' — ' + truncate(message, 200));
            markTypeScanResult(metadataType.Id, 'Failed', truncate(message, 32768));
        }
    }

    /**
     * Sparse update — only Id + scan fields (avoids non-updateable MD fields on the SObject).
     */
    private static void markTypeScanResult(Id typeId, String status, String errorMessage) {
        update new Metadata_Type__c(
            Id = typeId,
            Last_Scan_Status__c = status,
            Last_Scan_Error__c = errorMessage,
            Last_Scanned_At__c = System.now()
        );
    }

    public void finish(Database.BatchableContext context) {
        String status;
        if (authFailed || (successTypeCount == 0 && failedTypeCount > 0)) {
            status = 'Failed';
        } else if (failedTypeCount > 0) {
            status = 'Partial';
        } else {
            status = 'Success';
        }

        List<String> summaryParts = new List<String>();
        for (String typeName : changeCountsByType.keySet()) {
            Integer count = changeCountsByType.get(typeName);
            if (count != null && count > 0) {
                summaryParts.add(typeName + ' — ' + count);
            }
        }
        summaryParts.sort();

        Organization__c orgRecord = new Organization__c(
            Id = organizationRecordId,
            Status__c = 'Pending',
            Last_Scan_Finished__c = System.now(),
            Last_Scan_Status__c = status,
            Last_Scan_Summary__c = summaryParts.isEmpty() ? null : String.join(summaryParts, ', '),
            Last_Scan_Error__c = failedTypeErrors.isEmpty()
                ? null
                : truncate(String.join(failedTypeErrors, '\n'), 32768)
        );
        update orgRecord;
    }

    private Integer scanOneType(Metadata_Type__c metadataType) {
        List<MetadataComponentInfo> remoteComponents = MetadataApiClient.listMetadata(
            organizationSalesforceId,
            metadataType.Type__c
        );

        Map<String, Metadata_Component__c> existingByKey = new Map<String, Metadata_Component__c>();
        for (Metadata_Component__c row : [
            SELECT Id, Key__c, Full_Name__c, File_Name__c, Namespace_Prefix__c, Manageable_State__c,
                   Created_By_Name__c, Created_Date__c, Last_Modified_By_Name__c, Last_Modified_Date__c,
                   Change_Type__c, Name
            FROM Metadata_Component__c
            WHERE Metadata_Type__c = :metadataType.Id
        ]) {
            existingByKey.put(row.Key__c, row);
        }

        Set<String> seenKeys = new Set<String>();
        List<Metadata_Component__c> upserts = new List<Metadata_Component__c>();
        Integer changes = 0;

        for (MetadataComponentInfo info : remoteComponents) {
            if (String.isBlank(info.fullName)) {
                continue;
            }
            String key = buildKey(organizationSalesforceId, metadataType.Type__c, info.fullName);
            seenKeys.add(key);

            Metadata_Component__c existing = existingByKey.get(key);
            if (existing == null) {
                Metadata_Component__c created = buildComponent(metadataType, info, key);
                created.Change_Type__c = 'Added';
                upserts.add(created);
                changes++;
                continue;
            }

            if (datesDiffer(existing.Last_Modified_Date__c, info.lastModifiedDate)) {
                applyComponentFields(existing, info);
                existing.Change_Type__c = 'Modified';
                upserts.add(existing);
                changes++;
            }
        }

        for (String key : existingByKey.keySet()) {
            if (seenKeys.contains(key)) {
                continue;
            }
            Metadata_Component__c missing = existingByKey.get(key);
            if (missing.Change_Type__c != 'Deleted') {
                missing.Change_Type__c = 'Deleted';
                upserts.add(missing);
                changes++;
            }
        }

        if (!upserts.isEmpty()) {
            upsert upserts Key__c;
        }
        return changes;
    }

    private Metadata_Component__c buildComponent(
        Metadata_Type__c metadataType,
        MetadataComponentInfo info,
        String key
    ) {
        Metadata_Component__c row = new Metadata_Component__c();
        row.Key__c = key;
        row.Metadata_Type__c = metadataType.Id;
        row.Organization__c = organizationRecordId;
        row.Name = truncateName(info.fullName);
        applyComponentFields(row, info);
        return row;
    }

    private void applyComponentFields(Metadata_Component__c row, MetadataComponentInfo info) {
        row.Full_Name__c = info.fullName;
        row.File_Name__c = info.fileName;
        row.Namespace_Prefix__c = info.namespacePrefix;
        row.Manageable_State__c = info.manageableState;
        row.Created_By_Name__c = info.createdByName;
        row.Created_Date__c = info.createdDate;
        row.Last_Modified_By_Name__c = info.lastModifiedByName;
        row.Last_Modified_Date__c = info.lastModifiedDate;
        if (String.isNotBlank(info.fullName)) {
            row.Name = truncateName(info.fullName);
        }
    }

    private static String buildKey(String orgId, String typeName, String fullName) {
        return orgId + '_' + typeName + '_' + fullName;
    }

    private static Boolean datesDiffer(Datetime localValue, Datetime remoteValue) {
        if (localValue == null && remoteValue == null) {
            return false;
        }
        if (localValue == null || remoteValue == null) {
            return true;
        }
        return localValue.getTime() != remoteValue.getTime();
    }

    private static Boolean isAuthorizationError(Exception e) {
        String message = e.getMessage() == null ? '' : e.getMessage().toLowerCase();
        if (e instanceof MetadataApiException) {
            MetadataApiException apiEx = (MetadataApiException) e;
            String code = apiEx.faultCode == null ? '' : apiEx.faultCode.toLowerCase();
            if (code.contains('invalid_session') || code.contains('invalid_login')) {
                return true;
            }
        }
        return message.contains('invalid_session')
            || message.contains('authorization failed')
            || message.contains('unauthorized');
    }

    private static String truncate(String value, Integer maxLen) {
        if (value == null) {
            return null;
        }
        return value.length() <= maxLen ? value : value.substring(0, maxLen);
    }

    private static String truncateName(String value) {
        return truncate(value, 80);
    }
}
