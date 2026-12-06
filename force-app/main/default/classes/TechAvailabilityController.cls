public with sharing class TechAvailabilityController {
    @AuraEnabled(cacheable=true)
    public static List<TechnicianAvailabilityRow> getTechnicians() {
        List<Technician__c> records = [
            SELECT Id, Name, Email__c, Phone_Number__c, Experience_Years__c,
                   Availability_Status__c
            FROM Technician__c
            WITH USER_MODE
            ORDER BY Name
            LIMIT 500
        ];
        List<TechnicianAvailabilityRow> rows = new List<TechnicianAvailabilityRow>();
        for (Technician__c technician : records) {
            rows.add(new TechnicianAvailabilityRow(technician));
        }
        return rows;
    }
}