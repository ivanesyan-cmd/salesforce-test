import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';
import hasAdminPermission from '@salesforce/customPermission/Metadata_Monitor_Admin';
import testConnection from '@salesforce/apex/OrganizationConnectionController.testConnection';
import saveConnection from '@salesforce/apex/OrganizationConnectionController.saveConnection';

/**
 * Form to connect a Salesforce org or edit credentials.
 * Secrets are write-only and never rendered back from the server.
 */
export default class OrganizationConnectionForm extends NavigationMixin(LightningElement) {
    /** Existing Organization__c Id when editing credentials */
    @api recordId;

    responsibleUserId = null;
    isBusy = false;
    errorMessage = '';
    infoMessage = '';

    get isAdmin() {
        return hasAdminPermission;
    }

    get isEditMode() {
        return Boolean(this.recordId);
    }

    get cardTitle() {
        return this.isEditMode ? 'Edit credentials' : 'Connect organization';
    }

    get saveLabel() {
        return this.isEditMode ? 'Save credentials' : 'Save';
    }

    get disableActions() {
        return this.isBusy || !this.isAdmin;
    }

    handleUserChange(event) {
        this.responsibleUserId = event.detail.recordId;
    }

    /**
     * Read current field values from the UI at submit time.
     */
    readField(fieldName) {
        const input = this.template.querySelector(`[data-field="${fieldName}"]`);
        return input ? input.value : '';
    }

    /**
     * Build Apex input DTO. Never reads secrets from the server.
     */
    buildInput() {
        return {
            name: this.readField('name'),
            myDomainUrl: this.readField('myDomainUrl'),
            clientId: this.readField('clientId'),
            clientSecret: this.readField('clientSecret'),
            responsibleUserId: this.responsibleUserId,
            organizationRecordId: this.recordId || null
        };
    }

    async handleTest() {
        if (!this.isAdmin) {
            return;
        }
        this.isBusy = true;
        this.errorMessage = '';
        this.infoMessage = '';
        try {
            const result = await testConnection({ input: this.buildInput() });
            this.infoMessage = `${result.message}. Org Id: ${result.organizationSalesforceId}`;
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Success',
                    message: result.message,
                    variant: 'success'
                })
            );
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isBusy = false;
        }
    }

    async handleSave() {
        if (!this.isAdmin) {
            return;
        }
        this.isBusy = true;
        this.errorMessage = '';
        this.infoMessage = '';
        try {
            const result = await saveConnection({ input: this.buildInput() });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Success',
                    message: result.message,
                    variant: 'success'
                })
            );
            if (result.organizationId) {
                this[NavigationMixin.Navigate]({
                    type: 'standard__recordPage',
                    attributes: {
                        recordId: result.organizationId,
                        objectApiName: 'Organization__c',
                        actionName: 'view'
                    }
                });
            }
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isBusy = false;
        }
    }

    reduceError(error) {
        if (!error) {
            return 'Unexpected error';
        }
        if (Array.isArray(error.body)) {
            return error.body.map((e) => e.message).join(', ');
        }
        if (error.body && typeof error.body.message === 'string') {
            return error.body.message;
        }
        return error.message || 'Unexpected error';
    }
}