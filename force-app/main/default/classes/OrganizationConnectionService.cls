/**
 * Connect / update Salesforce orgs for Metadata Drift Monitor.
 * Callouts first, then DML. Secrets never returned to the caller.
 */
public with sharing class OrganizationConnectionService {
    private static final String ADMIN_PERMISSION = 'Metadata_Monitor_Admin';

    public class ConnectionException extends Exception {
    }

    public class ConnectionResult {
        @AuraEnabled public Id organizationId;
        @AuraEnabled public String organizationSalesforceId;
        @AuraEnabled public String name;
        @AuraEnabled public String message;
    }

    /**
     * Test Client Credentials without saving records.
     */
    public static ConnectionResult testConnection(OrganizationConnectionRequest input) {
        requireAdmin();
        validateCredentialsInput(input, false);

        OrganizationAuthService.TokenResult token = OrganizationAuthService.requestToken(
            input.myDomainUrl,
            input.clientId,
            input.clientSecret
        );

        ConnectionResult result = new ConnectionResult();
        result.organizationSalesforceId = token.organizationId;
        result.message = 'Connection successful';
        return result;
    }

    /**
     * Create or update Organization__c and store credentials after a successful token callout.
     */
    public static ConnectionResult saveConnection(OrganizationConnectionRequest input) {
        requireAdmin();
        Boolean isUpdate = input.organizationRecordId != null;
        validateCredentialsInput(input, isUpdate);

        String clientId = input.clientId;
        String clientSecret = input.clientSecret;
        String myDomainUrl = input.myDomainUrl;

        if (isUpdate) {
            Organization__c existing = [
                SELECT Id, Name, Organization_Id__c, Responsible_User__c
                FROM Organization__c
                WHERE Id = :input.organizationRecordId
                LIMIT 1
            ];
            Organization_Credential__c existingCred = Organization_Credential__c.getInstance(
                existing.Organization_Id__c
            );
            if (existingCred == null) {
                throw new ConnectionException('Check Client Id / Secret and the External Client App settings');
            }
            if (String.isBlank(myDomainUrl)) {
                myDomainUrl = existingCred.My_Domain_Url__c;
            }
            if (String.isBlank(clientId)) {
                clientId = existingCred.Client_Id__c;
            }
            if (String.isBlank(clientSecret)) {
                throw new ConnectionException('Check Client Id / Secret and the External Client App settings');
            }
        }

        OrganizationAuthService.TokenResult token = OrganizationAuthService.requestToken(
            myDomainUrl,
            clientId,
            clientSecret
        );

        Organization__c orgRecord;
        if (isUpdate) {
            Organization__c current = [
                SELECT Id, Name, Organization_Id__c, Responsible_User__c
                FROM Organization__c
                WHERE Id = :input.organizationRecordId
                LIMIT 1
            ];
            orgRecord = new Organization__c(
                Id = current.Id,
                Name = String.isBlank(input.name) ? current.Name : input.name,
                Organization_Id__c = token.organizationId,
                Responsible_User__c = input.responsibleUserId != null
                    ? input.responsibleUserId
                    : current.Responsible_User__c
            );
            update orgRecord;
        } else {
            orgRecord = new Organization__c(
                Name = input.name,
                Organization_Id__c = token.organizationId,
                Responsible_User__c = input.responsibleUserId
            );
            insert orgRecord;
        }

        upsertCredential(
            token.organizationId,
            myDomainUrl,
            clientId,
            clientSecret,
            token.accessToken
        );

        ConnectionResult result = new ConnectionResult();
        result.organizationId = orgRecord.Id;
        result.organizationSalesforceId = token.organizationId;
        result.name = orgRecord.Name;
        result.message = isUpdate ? 'Credentials updated' : 'Organization connected';
        return result;
    }

    private static void upsertCredential(
        String organizationId,
        String myDomainUrl,
        String clientId,
        String clientSecret,
        String accessToken
    ) {
        Organization_Credential__c cred = Organization_Credential__c.getInstance(organizationId);
        if (cred == null) {
            cred = new Organization_Credential__c();
            cred.Name = organizationId;
        }
        cred.My_Domain_Url__c = myDomainUrl.removeEnd('/');
        cred.Client_Id__c = clientId;
        cred.Client_Secret__c = clientSecret;
        cred.Access_Token__c = accessToken;
        upsert cred;
    }

    private static void requireAdmin() {
        if (!FeatureManagement.checkPermission(ADMIN_PERMISSION)) {
            throw new ConnectionException('You do not have permission to manage organizations');
        }
    }

    private static void validateCredentialsInput(OrganizationConnectionRequest input, Boolean isUpdate) {
        if (input == null) {
            throw new ConnectionException('Check Client Id / Secret and the External Client App settings');
        }
        if (!isUpdate && String.isBlank(input.name)) {
            throw new ConnectionException('Name is required');
        }
        if (!isUpdate && String.isBlank(input.myDomainUrl)) {
            throw new ConnectionException('Add My Domain URL to the form or Remote Site Settings');
        }
        if (!isUpdate && (String.isBlank(input.clientId) || String.isBlank(input.clientSecret))) {
            throw new ConnectionException('Check Client Id / Secret and the External Client App settings');
        }
    }
}