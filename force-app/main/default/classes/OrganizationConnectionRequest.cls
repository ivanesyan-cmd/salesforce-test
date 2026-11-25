/**
 * DTO for organization connect / credential edit from LWC.
 */
public class OrganizationConnectionRequest {
    @AuraEnabled public String name { get; set; }
    @AuraEnabled public String myDomainUrl { get; set; }
    @AuraEnabled public String clientId { get; set; }
    @AuraEnabled public String clientSecret { get; set; }
    @AuraEnabled public Id responsibleUserId { get; set; }
    @AuraEnabled public Id organizationRecordId { get; set; }
}