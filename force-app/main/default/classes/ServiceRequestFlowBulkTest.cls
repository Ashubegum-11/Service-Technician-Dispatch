@IsTest(SeeAllData=false)
private class ServiceRequestFlowBulkTest {
    private static String activePicklistValue(Schema.DescribeFieldResult fieldDescribe) {
        for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        System.assert(false, 'Expected an active picklist value for ' + fieldDescribe.getName());
        return null;
    }

    @IsTest
    static void beforeSavePriorityFlowProcessesTwoHundredRequests() {
        Customer__c customer = new Customer__c(
            Name = 'Flow Bulk Test Customer',
            Customer_Email__c = 'flow.bulk@example.test',
            Phone_Number__c = '8005550188',
            Street_Address__c = '1 Flow Test Way',
            City__c = 'Test City',
            State__c = 'Test State',
            Postal_Code__c = '10001',
            Customer_Type__c = 'Residential'
        );
        insert customer;

        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        List<Service_Request__c> requests = new List<Service_Request__c>();
        for (Integer i = 0; i < 200; i++) {
            requests.add(new Service_Request__c(
                Name = 'Flow Bulk Request ' + i,
                Customer__c = customer.Id,
                Service_Category__c = category,
                Priority__c = null
            ));
        }

        Test.startTest();
        insert requests;
        Test.stopTest();

        Set<Id> requestIds = new Map<Id, Service_Request__c>(requests).keySet();
        List<Service_Request__c> savedRequests = [
            SELECT Id, Priority__c
            FROM Service_Request__c
            WHERE Id IN :requestIds
        ];
        System.assertEquals(200, savedRequests.size(), 'All 200 synthetic Service Requests should be inserted in the test transaction.');
        for (Service_Request__c request : savedRequests) {
            System.assertEquals('Medium', request.Priority__c, 'The before-save flow should apply the configured Medium default to a blank priority.');
        }
    }

    @IsTest
    static void cancelledRequestsCancelActiveAssignmentsInBulk() {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer('cancel-flow-bulk');
        insert customer;

        Technician__c technician = HomeEaseTestDataFactory.newTechnician(
            'cancel-flow-bulk',
            activePicklistValue(
                Schema.SObjectType.Technician__c.fields.Availability_Status__c
            )
        );
        insert technician;

        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        List<Service_Request__c> requests = new List<Service_Request__c>();
        for (Integer i = 0; i < 200; i++) {
            requests.add(new Service_Request__c(
                Name = 'Cancellation Flow Request ' + i,
                Customer__c = customer.Id,
                Service_Category__c = category,
                Priority__c = 'Low',
                Request_Status__c = 'New'
            ));
        }
        insert requests;

        List<Job_Assignment__c> assignments = new List<Job_Assignment__c>();
        for (Integer i = 0; i < 200; i++) {
            assignments.add(new Job_Assignment__c(
                Name = 'Cancellation Flow Assignment ' + i,
                Service_Request__c = requests[i].Id,
                Technician__c = technician.Id,
                Assignment_Status__c = 'Proposed',
                Assigned_On__c = DateTime.now()
            ));
        }
        assignments.add(new Job_Assignment__c(
            Name = 'Completed Cancellation Flow Assignment',
            Service_Request__c = requests[0].Id,
            Technician__c = technician.Id,
            Assignment_Status__c = 'Completed',
            Assigned_On__c = DateTime.now()
        ));
        assignments.add(new Job_Assignment__c(
            Name = 'Rejected Cancellation Flow Assignment',
            Service_Request__c = requests[1].Id,
            Technician__c = technician.Id,
            Assignment_Status__c = 'Rejected',
            Assigned_On__c = DateTime.now()
        ));
        insert assignments;

        for (Service_Request__c request : requests) {
            request.Request_Status__c = 'Cancelled';
        }

        Test.startTest();
        update requests;
        Test.stopTest();

        Set<Id> assignmentIds = new Map<Id, Job_Assignment__c>(assignments).keySet();
        Map<Id, Job_Assignment__c> savedAssignments = new Map<Id, Job_Assignment__c>([
            SELECT Id, Assignment_Status__c
            FROM Job_Assignment__c
            WHERE Id IN :assignmentIds
        ]);
        System.assertEquals(
            202,
            savedAssignments.size(),
            'All 200 active and two terminal synthetic assignments should remain available.'
        );
        for (Integer i = 0; i < 200; i++) {
            System.assertEquals(
                'Cancelled',
                savedAssignments.get(assignments[i].Id).Assignment_Status__c,
                'Each active assignment should be cancelled when its request is cancelled.'
            );
        }
        System.assertEquals(
            'Completed',
            savedAssignments.get(assignments[200].Id).Assignment_Status__c,
            'Completed assignment history must remain unchanged.'
        );
        System.assertEquals(
            'Rejected',
            savedAssignments.get(assignments[201].Id).Assignment_Status__c,
            'Rejected assignment history must remain unchanged.'
        );
    }
}