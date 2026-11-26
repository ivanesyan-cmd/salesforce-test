/**
 * Parsed metadata component from listMetadata.
 */
public class MetadataComponentInfo {
    @AuraEnabled public String fullName;
    @AuraEnabled public String fileName;
    @AuraEnabled public String createdByName;
    @AuraEnabled public Datetime createdDate;
    @AuraEnabled public String lastModifiedByName;
    @AuraEnabled public Datetime lastModifiedDate;
    @AuraEnabled public String namespacePrefix;
    @AuraEnabled public String manageableState;
}
