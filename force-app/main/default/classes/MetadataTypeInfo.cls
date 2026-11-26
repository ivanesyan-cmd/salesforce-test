/**
 * Parsed metadata type from describeMetadata.
 */
public class MetadataTypeInfo {
    @AuraEnabled public String xmlName;
    @AuraEnabled public List<String> childXmlNames;
    @AuraEnabled public Boolean inFolder;
    @AuraEnabled public String suffix;

    public MetadataTypeInfo() {
        this.childXmlNames = new List<String>();
    }
}
