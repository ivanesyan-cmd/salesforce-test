/**
 * AuraEnabled entry points for Organization connect / edit UI.
 */
public with sharing class OrganizationConnectionController {
    /**
     * Test connection using Client Credentials. Does not save.
     */
    @AuraEnabled
    public static OrganizationConnectionService.ConnectionResult testConnection(
        OrganizationConnectionRequest input
    ) {
        try {
            return OrganizationConnectionService.testConnection(input);
        } catch (OrganizationConnectionService.ConnectionException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (OrganizationAuthService.AuthException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (Exception e) {
            throw new AuraHandledException('Unable to test connection');
        }
    }

    /**
     * Save new org or update credentials. Returns record Id only — never secrets.
     */
    @AuraEnabled
    public static OrganizationConnectionService.ConnectionResult saveConnection(
        OrganizationConnectionRequest input
    ) {
        try {
            return OrganizationConnectionService.saveConnection(input);
        } catch (OrganizationConnectionService.ConnectionException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (OrganizationAuthService.AuthException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (Exception e) {
            throw new AuraHandledException('Unable to save connection');
        }
    }
}