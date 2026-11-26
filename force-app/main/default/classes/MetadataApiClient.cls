/**
 * Hand-built SOAP client for Metadata API describeMetadata / listMetadata.
 * Uses OrganizationAuthService for tokens. No apex-mdapi MetadataService.
 */
public with sharing class MetadataApiClient {
    private static final String API_VERSION = '68.0';
    private static final String SOAP_NS = 'http://schemas.xmlsoap.org/soap/envelope/';
    private static final String MET_NS = 'http://soap.sforce.com/2006/04/metadata';

    /**
     * describeMetadata for a connected org.
     *
     * @param organizationSalesforceId Organization_Id__c / credential Name
     * @return Parsed metadata types (including childXmlNames)
     */
    public static List<MetadataTypeInfo> describeMetadata(String organizationSalesforceId) {
        String body = buildDescribeEnvelope('{ACCESS_TOKEN}');
        Dom.Document doc = sendWithTokenRetry(organizationSalesforceId, body);
        return parseDescribeResponse(doc);
    }

    /**
     * listMetadata for one type in a connected org.
     *
     * @param organizationSalesforceId Organization_Id__c / credential Name
     * @param metadataType Metadata type API name (e.g. ApexClass)
     * @return Parsed components (0, 1, or many)
     */
    public static List<MetadataComponentInfo> listMetadata(
        String organizationSalesforceId,
        String metadataType
    ) {
        if (String.isBlank(metadataType)) {
            throw new MetadataApiException('INVALID_TYPE', 'Metadata type is required');
        }
        String body = buildListEnvelope('{ACCESS_TOKEN}', metadataType);
        Dom.Document doc = sendWithTokenRetry(organizationSalesforceId, body);
        return parseListResponse(doc);
    }

    private static Dom.Document sendWithTokenRetry(String organizationSalesforceId, String bodyTemplate) {
        Organization_Credential__c cred = requireCredential(organizationSalesforceId);
        String accessToken = OrganizationAuthService.getStoredToken(organizationSalesforceId);
        Boolean refreshed = false;

        if (String.isBlank(accessToken)) {
            OrganizationAuthService.TokenResult token = OrganizationAuthService.requestToken(
                cred.My_Domain_Url__c,
                cred.Client_Id__c,
                cred.Client_Secret__c
            );
            accessToken = token.accessToken;
            refreshed = true;
        }

        HttpResponse response = sendSoap(cred.My_Domain_Url__c, bodyTemplate.replace('{ACCESS_TOKEN}', accessToken));

        if (isInvalidSession(response)) {
            OrganizationAuthService.TokenResult token = OrganizationAuthService.requestToken(
                cred.My_Domain_Url__c,
                cred.Client_Id__c,
                cred.Client_Secret__c
            );
            accessToken = token.accessToken;
            refreshed = true;
            response = sendSoap(cred.My_Domain_Url__c, bodyTemplate.replace('{ACCESS_TOKEN}', accessToken));
            if (isInvalidSession(response)) {
                throw new MetadataApiException('INVALID_SESSION_ID', 'Authorization failed after token refresh');
            }
        }

        // DML only after callouts
        if (refreshed) {
            cred.Access_Token__c = accessToken;
            upsert cred;
        }

        return parseOrThrowFault(response);
    }

    private static Organization_Credential__c requireCredential(String organizationSalesforceId) {
        if (String.isBlank(organizationSalesforceId)) {
            throw new MetadataApiException('MISSING_ORG', 'Organization Id is required');
        }
        Organization_Credential__c cred = Organization_Credential__c.getInstance(organizationSalesforceId);
        if (cred == null || String.isBlank(cred.My_Domain_Url__c)) {
            throw new MetadataApiException(
                'MISSING_CREDENTIALS',
                'Check Client Id / Secret and the External Client App settings'
            );
        }
        return cred;
    }

    private static HttpResponse sendSoap(String myDomainUrl, String soapBody) {
        String baseUrl = myDomainUrl.removeEnd('/');
        HttpRequest req = new HttpRequest();
        req.setEndpoint(baseUrl + '/services/Soap/m/' + API_VERSION);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'text/xml; charset=UTF-8');
        req.setHeader('SOAPAction', '""');
        req.setBody(soapBody);
        req.setTimeout(120000);

        try {
            return new Http().send(req);
        } catch (System.CalloutException e) {
            if (e.getMessage() != null && e.getMessage().contains('Unauthorized endpoint')) {
                throw new MetadataApiException(
                    'UNAUTHORIZED_ENDPOINT',
                    'Add ' + baseUrl + ' to Remote Site Settings'
                );
            }
            throw new MetadataApiException('CALLOUT_ERROR', 'Metadata API callout failed');
        }
    }

    private static Boolean isInvalidSession(HttpResponse response) {
        String body = response.getBody();
        if (body == null) {
            return false;
        }
        String lower = body.toLowerCase();
        return lower.contains('invalid_session_id') || lower.contains('invalid session');
    }

    private static Dom.Document parseOrThrowFault(HttpResponse response) {
        Dom.Document doc = new Dom.Document();
        doc.load(response.getBody());

        Dom.XmlNode fault = findNode(doc.getRootElement(), 'Fault');
        if (fault != null) {
            String faultCode = textOf(findNode(fault, 'faultcode'));
            String faultString = textOf(findNode(fault, 'faultstring'));
            throw new MetadataApiException(
                String.isBlank(faultCode) ? 'SOAP_FAULT' : faultCode,
                String.isBlank(faultString) ? 'Metadata API fault' : faultString
            );
        }

        if (response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
            throw new MetadataApiException(
                'HTTP_' + response.getStatusCode(),
                'Metadata API request failed'
            );
        }
        return doc;
    }

    private static String buildDescribeEnvelope(String accessToken) {
        return ''
            + '<soapenv:Envelope xmlns:soapenv="' + SOAP_NS + '" xmlns:met="' + MET_NS + '">'
            + '<soapenv:Header>'
            + '<met:SessionHeader><met:sessionId>' + escapeXml(accessToken) + '</met:sessionId></met:SessionHeader>'
            + '</soapenv:Header>'
            + '<soapenv:Body>'
            + '<met:describeMetadata><met:asOfVersion>' + API_VERSION + '</met:asOfVersion></met:describeMetadata>'
            + '</soapenv:Body>'
            + '</soapenv:Envelope>';
    }

    private static String buildListEnvelope(String accessToken, String metadataType) {
        return ''
            + '<soapenv:Envelope xmlns:soapenv="' + SOAP_NS + '" xmlns:met="' + MET_NS + '">'
            + '<soapenv:Header>'
            + '<met:SessionHeader><met:sessionId>' + escapeXml(accessToken) + '</met:sessionId></met:SessionHeader>'
            + '</soapenv:Header>'
            + '<soapenv:Body>'
            + '<met:listMetadata>'
            + '<met:queries><met:type>' + escapeXml(metadataType) + '</met:type></met:queries>'
            + '<met:asOfVersion>' + API_VERSION + '</met:asOfVersion>'
            + '</met:listMetadata>'
            + '</soapenv:Body>'
            + '</soapenv:Envelope>';
    }

    private static List<MetadataTypeInfo> parseDescribeResponse(Dom.Document doc) {
        List<MetadataTypeInfo> types = new List<MetadataTypeInfo>();
        Dom.XmlNode result = findNode(doc.getRootElement(), 'result');
        if (result == null) {
            return types;
        }

        for (Dom.XmlNode child : result.getChildElements()) {
            if (localName(child) != 'metadataObjects') {
                continue;
            }
            MetadataTypeInfo info = new MetadataTypeInfo();
            info.xmlName = textOf(findChild(child, 'xmlName'));
            info.inFolder = 'true'.equalsIgnoreCase(textOf(findChild(child, 'inFolder')));
            info.suffix = textOf(findChild(child, 'suffix'));
            for (Dom.XmlNode nested : child.getChildElements()) {
                if (localName(nested) == 'childXmlNames') {
                    String childName = nested.getText();
                    if (String.isNotBlank(childName)) {
                        info.childXmlNames.add(childName.trim());
                    }
                }
            }
            if (String.isNotBlank(info.xmlName)) {
                types.add(info);
            }
        }
        return types;
    }

    private static List<MetadataComponentInfo> parseListResponse(Dom.Document doc) {
        List<MetadataComponentInfo> components = new List<MetadataComponentInfo>();
        // 0 results => no result nodes; 1 or many => one or more result nodes
        collectResultNodes(doc.getRootElement(), components);
        return components;
    }

    private static void collectResultNodes(Dom.XmlNode node, List<MetadataComponentInfo> components) {
        if (node == null) {
            return;
        }
        if (localName(node) == 'result' && hasComponentFields(node)) {
            components.add(parseComponent(node));
        }
        for (Dom.XmlNode child : node.getChildElements()) {
            collectResultNodes(child, components);
        }
    }

    private static Boolean hasComponentFields(Dom.XmlNode resultNode) {
        return findChild(resultNode, 'fullName') != null || findChild(resultNode, 'fileName') != null;
    }

    private static MetadataComponentInfo parseComponent(Dom.XmlNode resultNode) {
        MetadataComponentInfo info = new MetadataComponentInfo();
        info.fullName = textOf(findChild(resultNode, 'fullName'));
        info.fileName = textOf(findChild(resultNode, 'fileName'));
        info.createdByName = textOf(findChild(resultNode, 'createdByName'));
        info.createdDate = parseSoapDatetime(textOf(findChild(resultNode, 'createdDate')));
        info.lastModifiedByName = textOf(findChild(resultNode, 'lastModifiedByName'));
        info.lastModifiedDate = parseSoapDatetime(textOf(findChild(resultNode, 'lastModifiedDate')));
        info.namespacePrefix = textOf(findChild(resultNode, 'namespacePrefix'));
        info.manageableState = textOf(findChild(resultNode, 'manageableState'));
        return info;
    }

    private static Datetime parseSoapDatetime(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        // 2024-01-15T12:34:56.000Z or without millis
        String normalized = value.replace('T', ' ').replace('Z', '');
        if (normalized.contains('.')) {
            normalized = normalized.substring(0, normalized.indexOf('.'));
        }
        try {
            return Datetime.valueOfGmt(normalized);
        } catch (Exception e) {
            return null;
        }
    }

    private static Dom.XmlNode findNode(Dom.XmlNode node, String name) {
        if (node == null) {
            return null;
        }
        if (localName(node) == name) {
            return node;
        }
        for (Dom.XmlNode child : node.getChildElements()) {
            Dom.XmlNode found = findNode(child, name);
            if (found != null) {
                return found;
            }
        }
        return null;
    }

    private static Dom.XmlNode findChild(Dom.XmlNode node, String name) {
        if (node == null) {
            return null;
        }
        for (Dom.XmlNode child : node.getChildElements()) {
            if (localName(child) == name) {
                return child;
            }
        }
        return null;
    }

    private static String localName(Dom.XmlNode node) {
        if (node == null) {
            return null;
        }
        String name = node.getName();
        if (name != null && name.contains(':')) {
            return name.substringAfter(':');
        }
        return name;
    }

    private static String textOf(Dom.XmlNode node) {
        return node == null ? null : node.getText();
    }

    private static String escapeXml(String value) {
        if (value == null) {
            return '';
        }
        return value
            .replace('&', '&amp;')
            .replace('<', '&lt;')
            .replace('>', '&gt;')
            .replace('"', '&quot;')
            .replace('\'', '&apos;');
    }
}
