import { LightningElement, api } from 'lwc';

export default class TechnicianAvailabilityFilters extends LightningElement {
    @api availabilityOptions = [];
    searchTerm = '';
    availabilityFilter = '';

    handleSearchChange(event) {
        this.searchTerm = event.target.value || '';
        this.notifyFilterChange();
    }

    handleAvailabilityChange(event) {
        this.availabilityFilter = event.detail.value || '';
        this.notifyFilterChange();
    }

    notifyFilterChange() {
        this.dispatchEvent(new CustomEvent('filterchange', {
            detail: {
                searchTerm: this.searchTerm,
                availabilityFilter: this.availabilityFilter
            }
        }));
    }
}