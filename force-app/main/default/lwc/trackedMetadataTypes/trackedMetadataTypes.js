import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import hasAdminPermission from '@salesforce/customPermission/Metadata_Monitor_Admin';
import getTypes from '@salesforce/apex/MetadataTypeController.getTypes';
import refreshTypes from '@salesforce/apex/MetadataTypeController.refreshTypes';
import saveSelection from '@salesforce/apex/MetadataTypeController.saveSelection';

/**
 * Tracked metadata types on Organization record page.
 * Admin: refresh + dual-listbox save. Viewer: read-only list.
 */
export default class TrackedMetadataTypes extends LightningElement {
    @api recordId;

    allTypes = [];
    selectedIds = [];
    isBusy = false;
    errorMessage = '';
    wiredTypesResult;

    get isAdmin() {
        return hasAdminPermission;
    }

    get hasTypes() {
        return this.allTypes && this.allTypes.length > 0;
    }

    get options() {
        return (this.allTypes || []).map((t) => ({
            label: t.label,
            value: t.id
        }));
    }

    get disableActions() {
        return this.isBusy || !this.isAdmin;
    }

    get dualListboxDisabled() {
        return this.disableActions;
    }

    @wire(getTypes, { organizationRecordId: '$recordId' })
    wiredTypes(result) {
        this.wiredTypesResult = result;
        const { data, error } = result;
        if (data) {
            this.applyTypes(data);
            this.errorMessage = '';
        } else if (error) {
            this.errorMessage = this.reduceError(error);
        }
    }

    applyTypes(types) {
        this.allTypes = types || [];
        this.selectedIds = this.allTypes.filter((t) => t.isEnabled).map((t) => t.id);
    }

    handleListChange(event) {
        this.selectedIds = event.detail.value;
    }

    async handleRefresh() {
        if (!this.isAdmin) {
            return;
        }
        this.isBusy = true;
        this.errorMessage = '';
        try {
            const result = await refreshTypes({ organizationRecordId: this.recordId });
            this.applyTypes(result.types);
            await refreshApex(this.wiredTypesResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Types refreshed',
                    message: `Loaded ${result.totalTypes} types`,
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
        try {
            const types = await saveSelection({
                organizationRecordId: this.recordId,
                enabledTypeIds: this.selectedIds
            });
            this.applyTypes(types);
            await refreshApex(this.wiredTypesResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Saved',
                    message: 'Tracked types updated',
                    variant: 'success'
                })
            );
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
