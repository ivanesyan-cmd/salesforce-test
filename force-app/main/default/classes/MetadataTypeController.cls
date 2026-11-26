/**
 * AuraEnabled API for Tracked types UI on Organization record page.
 */
public with sharing class MetadataTypeController {
    @AuraEnabled
    public static MetadataTypeService.RefreshResult refreshTypes(Id organizationRecordId) {
        try {
            return MetadataTypeService.refreshTypes(organizationRecordId);
        } catch (MetadataTypeService.MetadataTypeException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (MetadataApiException e) {
            throw new AuraHandledException(
                String.isBlank(e.faultString) ? e.getMessage() : e.faultString
            );
        } catch (Exception e) {
            throw new AuraHandledException('Unable to refresh metadata types');
        }
    }

    @AuraEnabled
    public static List<MetadataTypeService.TypeOption> saveSelection(
        Id organizationRecordId,
        List<Id> enabledTypeIds
    ) {
        try {
            return MetadataTypeService.saveSelection(organizationRecordId, enabledTypeIds);
        } catch (MetadataTypeService.MetadataTypeException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (Exception e) {
            throw new AuraHandledException('Unable to save tracked types');
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<MetadataTypeService.TypeOption> getTypes(Id organizationRecordId) {
        try {
            return MetadataTypeService.listTypeOptions(organizationRecordId);
        } catch (MetadataTypeService.MetadataTypeException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (Exception e) {
            throw new AuraHandledException('Unable to load metadata types');
        }
    }
}
