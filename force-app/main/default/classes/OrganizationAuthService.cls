/**
 * OAuth Client Credentials for connected orgs.
 * Token is stored in Organization_Credential__c; never log secrets.
 */
public with sharing class OrganizationAuthService {
    public class AuthException extends Exception {
    }

    public class TokenResult {
        public String accessToken;
        public String organizationId;
        public String instanceUrl;
    }

    /**
     * Request a new access token via Client Credentials Flow.
     * Does not perform DML — caller saves after all callouts.
     *
     * @param myDomainUrl My Domain URL of the connected org
     * @param clientId External Client App Consumer Key
     * @param clientSecret External Client App Consumer Secret
     * @return Parsed token payload (token, org id, instance url)
     */
    public static TokenResult requestToken(String myDomainUrl, String clientId, String clientSecret) {
        if (String.isBlank(myDomainUrl) || String.isBlank(clientId) || String.isBlank(clientSecret)) {
            throw new AuthException('Check Client Id / Secret and the External Client App settings');
        }

        String baseUrl = myDomainUrl.removeEnd('/');
        HttpRequest req = new HttpRequest();
        req.setEndpoint(baseUrl + '/services/oauth2/token');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setBody(
            'grant_type=client_credentials'
            + '&client_id=' + EncodingUtil.urlEncode(clientId, 'UTF-8')
            + '&client_secret=' + EncodingUtil.urlEncode(clientSecret, 'UTF-8')
        );

        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (System.CalloutException e) {
            if (e.getMessage() != null && e.getMessage().contains('Unauthorized endpoint')) {
                throw new AuthException('Add ' + baseUrl + ' to Remote Site Settings');
            }
            throw new AuthException('Check Client Id / Secret and the External Client App settings');
        }

        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AuthException(mapOAuthError(res.getBody()));
        }

        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        String accessToken = (String) payload.get('access_token');
        String idUrl = (String) payload.get('id');
        String instanceUrl = (String) payload.get('instance_url');

        if (String.isBlank(accessToken) || String.isBlank(idUrl)) {
            throw new AuthException('Check Client Id / Secret and the External Client App settings');
        }

        TokenResult result = new TokenResult();
        result.accessToken = accessToken;
        result.organizationId = extractOrgId(idUrl);
        result.instanceUrl = String.isBlank(instanceUrl) ? baseUrl : instanceUrl;
        return result;
    }

    /**
     * Read stored token for org. Returns null if missing.
     *
     * @param organizationId Connected org Id (credential Name)
     * @return Access token or null
     */
    public static String getStoredToken(String organizationId) {
        Organization_Credential__c cred = Organization_Credential__c.getInstance(organizationId);
        if (cred == null || String.isBlank(cred.Access_Token__c)) {
            return null;
        }
        return cred.Access_Token__c;
    }

    /**
     * Extract org Id from OAuth id URL (.../id/00D.../005...).
     */
    private static String extractOrgId(String idUrl) {
        List<String> parts = idUrl.split('/');
        if (parts.size() < 2) {
            throw new AuthException('Check Client Id / Secret and the External Client App settings');
        }
        return parts[parts.size() - 2];
    }

    /**
     * Map OAuth error body to a safe user-facing message (no secrets).
     */
    private static String mapOAuthError(String body) {
        String lower = body == null ? '' : body.toLowerCase();
        if (lower.contains('invalid_client') || lower.contains('invalid_grant')) {
            return 'Check Client Id / Secret and the External Client App settings';
        }
        return 'Check Client Id / Secret and the External Client App settings';
    }
}