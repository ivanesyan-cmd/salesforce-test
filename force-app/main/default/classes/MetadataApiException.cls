/**
 * SOAP / Metadata API error with faultcode and faultstring.
 */
public class MetadataApiException extends Exception {
    public String faultCode;
    public String faultString;

    public MetadataApiException(String faultCode, String faultString) {
        this(faultString);
        this.faultCode = faultCode;
        this.faultString = faultString;
    }
}
