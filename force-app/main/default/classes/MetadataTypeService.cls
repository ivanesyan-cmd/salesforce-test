/**
 * Load metadata types from a connected org and persist tracked selection.
 * Refresh preserves existing Is_Enabled__c values.
 */
public with sharing class MetadataTypeService {
    private static final String ADMIN_PERMISSION = 'Metadata_Monitor_Admin';

    public class MetadataTypeException extends Exception {
    }

    public class TypeOption {
        @AuraEnabled public Id id;
        @AuraEnabled public String typeApiName;
        @AuraEnabled public String label;
        @AuraEnabled public Boolean isEnabled;
        @AuraEnabled public Boolean isChild;
    }

    public class RefreshResult {
        @AuraEnabled public Integer totalTypes;
        @AuraEnabled public Integer createdCount;
        @AuraEnabled public Integer updatedCount;
        @AuraEnabled public List<TypeOption> types;
    }

    /**
     * Call describeMetadata and upsert Metadata_Type__c rows for the org.
     * Existing Is_Enabled__c is never reset.
     */
    public static RefreshResult refreshTypes(Id organizationRecordId) {
        requireAdmin();
        Organization__c orgRecord = requireOrganization(organizationRecordId);

        // Callout first
        List<MetadataTypeInfo> described = MetadataApiClient.describeMetadata(orgRecord.Organization_Id__c);

        Map<String, Metadata_Type__c> existingByKey = loadExistingByKey(organizationRecordId);
        List<Metadata_Type__c> parentsToUpsert = new List<Metadata_Type__c>();
        List<ChildDraft> childDrafts = new List<ChildDraft>();
        Integer createdCount = 0;
        Integer updatedCount = 0;

        for (MetadataTypeInfo info : described) {
            if (String.isBlank(info.xmlName)) {
                continue;
            }
            String parentKey = parentKey(info.xmlName);
            Metadata_Type__c parent = existingByKey.get(parentKey);
            if (parent == null) {
                parent = new Metadata_Type__c(
                    Organization__c = organizationRecordId,
                    Name = truncateName(info.xmlName),
                    Type__c = info.xmlName,
                    In_Folder__c = info.inFolder == true,
                    Is_Child__c = false,
                    Suffix__c = info.suffix,
                    Is_Enabled__c = false
                );
                createdCount++;
            } else {
                parent.In_Folder__c = info.inFolder == true;
                parent.Suffix__c = info.suffix;
                parent.Is_Child__c = false;
                parent.Name = truncateName(info.xmlName);
                // Is_Enabled__c intentionally unchanged
                updatedCount++;
            }
            parentsToUpsert.add(parent);

            if (info.childXmlNames != null) {
                for (String childName : info.childXmlNames) {
                    if (String.isBlank(childName)) {
                        continue;
                    }
                    ChildDraft draft = new ChildDraft();
                    draft.parentApiName = info.xmlName;
                    draft.childApiName = childName;
                    draft.suffix = info.suffix;
                    childDrafts.add(draft);
                }
            }
        }

        // DML after callout: parents first so children can link Parent_Type__c
        upsert parentsToUpsert;

        // Rebuild map with Ids after parent upsert
        existingByKey = loadExistingByKey(organizationRecordId);
        Map<String, Id> parentIdByApiName = new Map<String, Id>();
        for (Metadata_Type__c row : existingByKey.values()) {
            if (row.Is_Child__c != true) {
                parentIdByApiName.put(row.Type__c, row.Id);
            }
        }

        List<Metadata_Type__c> childrenToUpsert = new List<Metadata_Type__c>();
        for (ChildDraft draft : childDrafts) {
            Id parentId = parentIdByApiName.get(draft.parentApiName);
            if (parentId == null) {
                continue;
            }
            String key = childKey(draft.parentApiName, draft.childApiName);
            String displayName = draft.parentApiName + ' → ' + draft.childApiName;
            Metadata_Type__c child = existingByKey.get(key);
            if (child == null) {
                child = new Metadata_Type__c(
                    Organization__c = organizationRecordId,
                    Name = truncateName(displayName),
                    Type__c = draft.childApiName,
                    In_Folder__c = false,
                    Is_Child__c = true,
                    Parent_Type__c = parentId,
                    Suffix__c = draft.suffix,
                    Is_Enabled__c = false
                );
                createdCount++;
            } else {
                child.Parent_Type__c = parentId;
                child.Is_Child__c = true;
                child.Name = truncateName(displayName);
                child.Suffix__c = draft.suffix;
                updatedCount++;
            }
            childrenToUpsert.add(child);
        }

        if (!childrenToUpsert.isEmpty()) {
            upsert childrenToUpsert;
        }

        RefreshResult result = new RefreshResult();
        result.createdCount = createdCount;
        result.updatedCount = updatedCount;
        result.types = listTypeOptions(organizationRecordId);
        result.totalTypes = result.types.size();
        return result;
    }

    /**
     * Persist dual-listbox selection: selected Ids => enabled, others => disabled.
     */
    public static List<TypeOption> saveSelection(Id organizationRecordId, List<Id> enabledTypeIds) {
        requireAdmin();
        requireOrganization(organizationRecordId);

        Set<Id> enabledIds = enabledTypeIds == null
            ? new Set<Id>()
            : new Set<Id>(enabledTypeIds);

        List<Metadata_Type__c> rows = [
            SELECT Id, Is_Enabled__c
            FROM Metadata_Type__c
            WHERE Organization__c = :organizationRecordId
        ];

        for (Metadata_Type__c row : rows) {
            row.Is_Enabled__c = enabledIds.contains(row.Id);
        }
        update rows;

        return listTypeOptions(organizationRecordId);
    }

    /**
     * Read-only list for the UI (admin and viewer).
     */
    public static List<TypeOption> listTypeOptions(Id organizationRecordId) {
        requireOrganization(organizationRecordId);

        List<Metadata_Type__c> rows = [
            SELECT Id, Name, Type__c, Is_Enabled__c, Is_Child__c, Parent_Type__r.Type__c
            FROM Metadata_Type__c
            WHERE Organization__c = :organizationRecordId
            ORDER BY Is_Child__c ASC, Type__c ASC
        ];

        List<TypeOption> options = new List<TypeOption>();
        for (Metadata_Type__c row : rows) {
            TypeOption option = new TypeOption();
            option.id = row.Id;
            option.typeApiName = row.Type__c;
            option.isEnabled = row.Is_Enabled__c;
            option.isChild = row.Is_Child__c;
            if (row.Is_Child__c == true && row.Parent_Type__r != null) {
                option.label = row.Parent_Type__r.Type__c + ' → ' + row.Type__c;
            } else {
                option.label = row.Type__c;
            }
            options.add(option);
        }
        return options;
    }

    private class ChildDraft {
        public String parentApiName;
        public String childApiName;
        public String suffix;
    }

    private static Map<String, Metadata_Type__c> loadExistingByKey(Id organizationRecordId) {
        Map<String, Metadata_Type__c> byKey = new Map<String, Metadata_Type__c>();
        for (Metadata_Type__c row : [
            SELECT Id, Name, Type__c, In_Folder__c, Is_Child__c, Parent_Type__c,
                   Parent_Type__r.Type__c, Suffix__c, Is_Enabled__c, Organization__c
            FROM Metadata_Type__c
            WHERE Organization__c = :organizationRecordId
        ]) {
            if (row.Is_Child__c == true && row.Parent_Type__r != null) {
                byKey.put(childKey(row.Parent_Type__r.Type__c, row.Type__c), row);
            } else {
                byKey.put(parentKey(row.Type__c), row);
            }
        }
        return byKey;
    }

    private static String parentKey(String typeApiName) {
        return 'P:' + typeApiName;
    }

    private static String childKey(String parentApiName, String childApiName) {
        return 'C:' + parentApiName + ':' + childApiName;
    }

    private static String truncateName(String value) {
        if (value == null) {
            return null;
        }
        return value.length() <= 80 ? value : value.substring(0, 80);
    }

    private static Organization__c requireOrganization(Id organizationRecordId) {
        if (organizationRecordId == null) {
            throw new MetadataTypeException('Organization is required');
        }
        List<Organization__c> rows = [
            SELECT Id, Name, Organization_Id__c
            FROM Organization__c
            WHERE Id = :organizationRecordId
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new MetadataTypeException('Organization not found');
        }
        if (String.isBlank(rows[0].Organization_Id__c)) {
            throw new MetadataTypeException('Organization Id is missing. Reconnect the org.');
        }
        return rows[0];
    }

    private static void requireAdmin() {
        if (!FeatureManagement.checkPermission(ADMIN_PERMISSION)) {
            throw new MetadataTypeException('You do not have permission to manage metadata types');
        }
    }
}
