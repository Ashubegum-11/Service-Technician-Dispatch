@IsTest
public class HomeEaseTestDataFactory {
    public static Customer__c newCustomer(String token) {
        return new Customer__c(
            Name = 'Dispatch Test Customer ' + token,
            Customer_Email__c = 'dispatch.' + token + '@example.test',
            Phone_Number__c = '9' + token.replace('_', ''),
            Street_Address__c = '1 Test Street',
            City__c = 'Test City',
            State__c = 'Test State',
            Postal_Code__c = '12345',
            Customer_Type__c = activeValue(
                Schema.SObjectType.Customer__c.fields.Customer_Type__c
            )
        );
    }

    public static Technician__c newTechnician(String token, String availability) {
        return new Technician__c(
            Name = 'Dispatch Test Technician ' + token,
            Email__c = 'technician.' + token + '@example.test',
            Phone_Number__c = '8' + token.replace('_', ''),
            Experience_Years__c = 5,
            Service_Area__c = 'Test Zone',
            Availability_Status__c = availability,
            Joining_Date__c = Date.today()
        );
    }

    public static Skill__c newActiveSkill(String category) {
        return new Skill__c(Name = category, Active__c = true);
    }

    public static Technician_Skill__c newTechnicianSkill(
        Id technicianId, Id skillId, String skillLevel
    ) {
        return new Technician_Skill__c(
            Technician__c = technicianId,
            Skill__c = skillId,
            Skill_Level__c = skillLevel
        );
    }

    public static Service_Request__c newRequest(
        Id customerId, String category, String priority, String status, String label
    ) {
        return new Service_Request__c(
            Name = label,
            Customer__c = customerId,
            Service_Category__c = category,
            Priority__c = priority,
            Request_Status__c = status
        );
    }

    public static List<Job_Assignment__c> newOpenAssignments(
        Id requestId, Id technicianId, Integer count, String token
    ) {
        List<Job_Assignment__c> assignments = new List<Job_Assignment__c>();
        for (Integer i = 0; i < count; i++) {
            assignments.add(new Job_Assignment__c(
                Name = 'Existing dispatch workload ' + token + ' ' + i,
                Service_Request__c = requestId,
                Technician__c = technicianId,
                Assignment_Status__c = 'Assigned',
                Assigned_On__c = DateTime.now()
            ));
        }
        return assignments;
    }

    private static String activeValue(Schema.DescribeFieldResult fieldDescribe) {
        for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        System.assert(false, 'Expected an active picklist value for ' + fieldDescribe.getName());
        return null;
    }
}