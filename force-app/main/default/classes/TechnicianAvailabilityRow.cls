public class TechnicianAvailabilityRow {
    @AuraEnabled public Id Id { get; set; }
    @AuraEnabled public String Name { get; set; }
    @AuraEnabled public String email { get; set; }
    @AuraEnabled public String phoneNumber { get; set; }
    @AuraEnabled public Decimal experienceYears { get; set; }
    @AuraEnabled public String availabilityStatus { get; set; }

    public TechnicianAvailabilityRow(Technician__c technician) {
        Id = technician.Id;
        Name = technician.Name;
        email = technician.Email__c;
        phoneNumber = technician.Phone_Number__c;
        experienceYears = technician.Experience_Years__c;
        availabilityStatus = technician.Availability_Status__c;
    }
}