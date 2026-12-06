import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getTechnicians from '@salesforce/apex/TechAvailabilityController.getTechnicians';

const COLUMNS = [
    { label: 'Technician', fieldName: 'Name', type: 'text' },
    { label: 'Email', fieldName: 'email', type: 'email' },
    { label: 'Phone', fieldName: 'phoneNumber', type: 'phone' },
    { label: 'Experience (Years)', fieldName: 'experienceYears', type: 'number' },
    { label: 'Availability', fieldName: 'availabilityStatus', type: 'text' }
];

export default class TechnicianAvailabilityDashboard extends LightningElement {
    @api title = 'Technician Availability';
    columns = COLUMNS;
    technicians = [];
    error;
    isLoading = true;
    wiredTechniciansResult;
    searchTerm = '';
    availabilityFilter = '';

    @wire(getTechnicians)
    wiredTechnicians(result) {
        this.wiredTechniciansResult = result;
        if (result.data) {
            this.technicians = result.data;
            this.error = undefined;
            this.isLoading = false;
        } else if (result.error) {
            this.technicians = [];
            this.error = this.reduceError(result.error);
            this.isLoading = false;
        }
    }

    get hasTechnicians() {
        return Array.isArray(this.technicians) && this.technicians.length > 0;
    }

    get availabilityOptions() {
        const values = [...new Set(
            this.technicians
                .map((technician) => technician.availabilityStatus)
                .filter(Boolean)
        )].sort((left, right) => left.localeCompare(right));

        return [
            { label: 'All availability statuses', value: '' },
            ...values.map((value) => ({ label: value, value }))
        ];
    }

    get filteredTechnicians() {
        const query = this.searchTerm.trim().toLowerCase();
        return this.technicians.filter((technician) => {
            const matchesSearch = !query ||
                (technician.Name || '').toLowerCase().includes(query) ||
                (technician.email || '').toLowerCase().includes(query);
            const matchesAvailability = !this.availabilityFilter ||
                technician.availabilityStatus === this.availabilityFilter;
            return matchesSearch && matchesAvailability;
        });
    }

    get hasFilteredTechnicians() {
        return this.filteredTechnicians.length > 0;
    }

    get isFilteredEmpty() {
        return this.hasTechnicians && !this.hasFilteredTechnicians;
    }

    get isEmpty() {
        return !this.isLoading && !this.error && !this.hasTechnicians;
    }

    async handleRefresh() {
        if (!this.wiredTechniciansResult) {
            return;
        }
        this.isLoading = true;
        try {
            await refreshApex(this.wiredTechniciansResult);
            this.dispatchEvent(new ShowToastEvent({
                title: 'Technicians refreshed',
                message: 'Technician availability is up to date.',
                variant: 'success'
            }));
        } catch (error) {
            this.error = this.reduceError(error);
            this.dispatchEvent(new ShowToastEvent({
                title: 'Refresh failed',
                message: this.error,
                variant: 'error'
            }));
        } finally {
            this.isLoading = false;
        }
    }

    async handleRetry() {
        this.isLoading = true;
        try {
            // An imperative call lets a user retry directly after a wire error.
            this.technicians = await getTechnicians();
            this.error = undefined;
        } catch (error) {
            this.technicians = [];
            this.error = this.reduceError(error);
        } finally {
            this.isLoading = false;
        }
    }

    handleFilterChange(event) {
        this.searchTerm = event.detail.searchTerm;
        this.availabilityFilter = event.detail.availabilityFilter;
    }

    reduceError(error) {
        if (Array.isArray(error?.body)) {
            return error.body.map((item) => item.message).join(', ');
        }
        return error?.body?.message || error?.message || 'Unable to load technician availability.';
    }
}