@IsTest
private class DispatchReadinessActionTest {
    private static String activeCategory() {
        for (Schema.PicklistEntry entry : Schema.SObjectType.Service_Request__c.fields.Service_Category__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        System.assert(false, 'The test requires an active Service Category picklist value.');
        return null;
    }

    private static DispatchReadinessAction.ReadinessRequest requestFor(Id requestId) {
        DispatchReadinessAction.ReadinessRequest input = new DispatchReadinessAction.ReadinessRequest();
        input.serviceRequestId = requestId;
        return input;
    }

    @IsTest
    static void eligibleRequestReturnsReadyWithoutCreatingAssignment() {
        String token = 'ready_' + String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(token);
        insert customer;
        String category = activeCategory();
        Service_Request__c requestRecord = HomeEaseTestDataFactory.newRequest(
            customer.Id, category, 'Low', 'New', 'Readiness positive ' + token
        );
        insert requestRecord;

        Skill__c skill = HomeEaseTestDataFactory.newActiveSkill(category);
        insert skill;
        Technician__c technician = HomeEaseTestDataFactory.newTechnician(token, 'Available');
        insert technician;
        insert HomeEaseTestDataFactory.newTechnicianSkill(technician.Id, skill.Id, 'Intermediate');

        Test.startTest();
        List<DispatchReadinessAction.ReadinessResult> results =
            DispatchReadinessAction.checkReadiness(
                new List<DispatchReadinessAction.ReadinessRequest>{ requestFor(requestRecord.Id) }
            );
        Test.stopTest();

        System.assertEquals(1, results.size(), 'One input must produce one aligned readiness result.');
        System.assertEquals(true, results[0].readyForDispatch, 'A New request with enabled dispatch and an available matching technician should be ready.');
        System.assertEquals('READY', results[0].reasonCode, 'A positive result should use the READY reason code.');
        System.assertEquals(requestRecord.Id, results[0].serviceRequestId, 'The result must identify the request it assessed.');
        System.assertEquals(0, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id], 'The readiness action must not create a Job Assignment.');
    }

    @IsTest
    static void invalidAndIneligibleInputsReturnSafeNegativeResults() {
        String token = 'negative_' + String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(token);
        insert customer;
        Service_Request__c assignedRequest = HomeEaseTestDataFactory.newRequest(
            customer.Id, activeCategory(), 'Low', 'Assigned', 'Readiness negative ' + token
        );
        insert assignedRequest;

        List<DispatchReadinessAction.ReadinessRequest> inputs = new List<DispatchReadinessAction.ReadinessRequest>{
            requestFor(assignedRequest.Id),
            requestFor(customer.Id),
            null,
            requestFor(null)
        };
        Test.startTest();
        List<DispatchReadinessAction.ReadinessResult> results = DispatchReadinessAction.checkReadiness(inputs);
        Test.stopTest();

        System.assertEquals(4, results.size(), 'The action must preserve one result per input, including null and invalid inputs.');
        System.assertEquals('STATUS_NOT_NEW', results[0].reasonCode, 'A request outside New status must not be reported ready.');
        System.assertEquals(false, results[0].readyForDispatch, 'An Assigned request must not be eligible for another dispatch.');
        System.assertEquals('REQUEST_NOT_FOUND', results[1].reasonCode, 'An ID belonging to another object must be handled as not found.');
        System.assertEquals('INVALID_INPUT', results[2].reasonCode, 'A null input row must return a structured invalid-input result.');
        System.assertEquals('INVALID_INPUT', results[3].reasonCode, 'A missing request ID must return a structured invalid-input result.');
    }

    @IsTest
    static void bulkTwoHundredRequestsAreAssessedWithoutAssignments() {
        String token = 'bulk_' + String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(token);
        insert customer;
        String category = activeCategory();
        List<Service_Request__c> requestRecords = new List<Service_Request__c>();
        List<DispatchReadinessAction.ReadinessRequest> inputs =
            new List<DispatchReadinessAction.ReadinessRequest>();
        for (Integer indexValue = 0; indexValue < 200; indexValue++) {
            requestRecords.add(HomeEaseTestDataFactory.newRequest(
                customer.Id, category, 'Low', 'New', 'Readiness bulk ' + indexValue + ' ' + token
            ));
        }
        insert requestRecords;

        Skill__c skill = HomeEaseTestDataFactory.newActiveSkill(category);
        insert skill;
        Technician__c technician = HomeEaseTestDataFactory.newTechnician(token, 'Available');
        insert technician;
        insert HomeEaseTestDataFactory.newTechnicianSkill(technician.Id, skill.Id, 'Intermediate');
        for (Service_Request__c requestRecord : requestRecords) {
            inputs.add(requestFor(requestRecord.Id));
        }

        Test.startTest();
        List<DispatchReadinessAction.ReadinessResult> results = DispatchReadinessAction.checkReadiness(inputs);
        Test.stopTest();

        System.assertEquals(200, results.size(), 'A 200-row input batch must return exactly 200 readiness results.');
        for (DispatchReadinessAction.ReadinessResult result : results) {
            System.assertEquals(true, result.readyForDispatch, 'Every synthetic New request should find the shared available matching technician.');
            System.assertEquals('READY', result.reasonCode, 'Every eligible request should report READY.');
        }
        Set<Id> requestIds = new Map<Id, Service_Request__c>(requestRecords).keySet();
        System.assertEquals(0, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c IN :requestIds], 'Bulk readiness assessment must not create any Job Assignments.');
    }
}
