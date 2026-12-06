@IsTest
private class ServiceRequestDispatchOutcomeActionTest {
    private static String token(String prefix) {
        return prefix + '_' + String.valueOf(Crypto.getRandomInteger()).replace('-', '');
    }
    private static String activeCategory() {
        for (Schema.PicklistEntry value : Schema.SObjectType.Service_Request__c.fields.Service_Category__c.getPicklistValues()) {
            if (value.isActive()) return value.getValue();
        }
        System.assert(false, 'An active Service Category value is required for dispatch outcome tests.');
        return null;
    }
    private static Service_Request__c makeRequest(String labelValue) {
        String key = token('outcome');
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(key);
        insert customer;
        Service_Request__c requestRecord = HomeEaseTestDataFactory.newRequest(
            customer.Id, activeCategory(), 'Low', 'Assigned', labelValue + ' ' + key
        );
        insert requestRecord;
        return requestRecord;
    }
    private static Technician__c makeTechnician() {
        Technician__c technician = HomeEaseTestDataFactory.newTechnician(token('tech'), 'Available');
        insert technician;
        return technician;
    }
    private static ServiceRequestDispatchOutcomeAction.OutcomeRequest inputFor(Id requestId) {
        ServiceRequestDispatchOutcomeAction.OutcomeRequest row = new ServiceRequestDispatchOutcomeAction.OutcomeRequest();
        row.serviceRequestId = requestId;
        return row;
    }

    @IsTest
    static void oneVisibleAssignmentReturnsDetailsWithoutChangingRecords() {
        Service_Request__c requestRecord = makeRequest('Single assignment');
        Technician__c technician = makeTechnician();
        insert HomeEaseTestDataFactory.newOpenAssignments(requestRecord.Id, technician.Id, 1, token('single'));
        Job_Assignment__c assignmentBefore = [
            SELECT Technician__c, Assignment_Status__c, Assigned_On__c
            FROM Job_Assignment__c
            WHERE Service_Request__c = :requestRecord.Id
            LIMIT 1
        ];
        String statusBefore = [SELECT Request_Status__c FROM Service_Request__c WHERE Id = :requestRecord.Id].Request_Status__c;
        Integer technicianCountBefore = [SELECT COUNT() FROM Technician__c];
        Integer requestCountBefore = [SELECT COUNT() FROM Service_Request__c];
        Test.startTest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeResult> results = ServiceRequestDispatchOutcomeAction.getOutcome(
            new List<ServiceRequestDispatchOutcomeAction.OutcomeRequest>{ inputFor(requestRecord.Id) }
        );
        Test.stopTest();
        System.assertEquals(1, results.size(), 'One request input must return exactly one outcome.');
        System.assertEquals('ASSIGNMENT_FOUND', results[0].resultCode, 'One visible related assignment should return ASSIGNMENT_FOUND.');
        System.assertEquals(true, results[0].assignmentFound, 'The outcome should report a visible assignment.');
        System.assertEquals(1, results[0].visibleAssignmentCount, 'Exactly one visible assignment should be counted.');
        System.assertEquals('Assigned', results[0].assignmentStatus, 'The visible assignment status should be returned.');
        System.assertEquals(technician.Name, results[0].technicianName, 'The readable technician name should be returned for one assignment.');
        System.assertNotEquals(null, results[0].assignedOn, 'The assignment timestamp should be returned when readable.');
        Job_Assignment__c assignmentAfter = [
            SELECT Technician__c, Assignment_Status__c, Assigned_On__c
            FROM Job_Assignment__c
            WHERE Service_Request__c = :requestRecord.Id
            LIMIT 1
        ];
        System.assertEquals(assignmentBefore.Technician__c, assignmentAfter.Technician__c,
            'The read-only action must not change the assigned technician.');
        System.assertEquals(assignmentBefore.Assignment_Status__c, assignmentAfter.Assignment_Status__c,
            'The read-only action must not change assignment status.');
        System.assertEquals(assignmentBefore.Assigned_On__c, assignmentAfter.Assigned_On__c,
            'The read-only action must not change the assignment timestamp.');
        System.assertEquals(statusBefore, [SELECT Request_Status__c FROM Service_Request__c WHERE Id = :requestRecord.Id].Request_Status__c, 'The read-only action must leave the Service Request unchanged.');
        System.assertEquals(technicianCountBefore, [SELECT COUNT() FROM Technician__c],
            'The action must not create or delete technicians.');
        System.assertEquals(requestCountBefore, [SELECT COUNT() FROM Service_Request__c],
            'The action must not create or delete Service Requests.');
    }

    @IsTest
    static void noVisibleAssignmentReturnsNeutralOutcome() {
        Service_Request__c requestRecord = makeRequest('No assignment');
        Test.startTest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeResult> results = ServiceRequestDispatchOutcomeAction.getOutcome(
            new List<ServiceRequestDispatchOutcomeAction.OutcomeRequest>{ inputFor(requestRecord.Id) }
        );
        Test.stopTest();
        System.assertEquals('NO_VISIBLE_ASSIGNMENT', results[0].resultCode, 'No visible row must not be described as proof no assignment exists.');
        System.assertEquals(false, results[0].assignmentFound, 'No assignment should be reported as visible.');
        System.assertEquals(0, results[0].visibleAssignmentCount, 'No visible assignment rows should produce a zero count.');
        System.assertEquals(null, results[0].technicianName, 'No technician details should be returned without one visible assignment.');
        System.assertEquals(0, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id], 'The action must not create an assignment when none is visible.');
    }

    @IsTest
    static void nullAndInvalidInputsReturnSafeAlignedResults() {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(token('invalid'));
        insert customer;
        ServiceRequestDispatchOutcomeAction.OutcomeRequest missingId = new ServiceRequestDispatchOutcomeAction.OutcomeRequest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeRequest> inputs =
            new List<ServiceRequestDispatchOutcomeAction.OutcomeRequest>{ null, missingId, inputFor(customer.Id) };
        Test.startTest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeResult> results = ServiceRequestDispatchOutcomeAction.getOutcome(inputs);
        Test.stopTest();
        System.assertEquals(3, results.size(), 'Null, missing-ID, and wrong-object inputs must each return one output.');
        System.assertEquals('INVALID_INPUT', results[0].resultCode, 'A null input row must return INVALID_INPUT.');
        System.assertEquals('INVALID_INPUT', results[1].resultCode, 'A null Service Request ID must return INVALID_INPUT.');
        System.assertEquals('INVALID_ID', results[2].resultCode, 'An ID from another object must return INVALID_ID.');
        System.assertEquals(null, results[2].serviceRequestId, 'A non-Service Request ID must not be echoed as a Service Request ID.');
    }

    @IsTest
    static void duplicateInputsReturnSeparateAlignedOutputsWithoutMutation() {
        Service_Request__c requestRecord = makeRequest('Duplicate input');
        Technician__c technician = makeTechnician();
        insert HomeEaseTestDataFactory.newOpenAssignments(requestRecord.Id, technician.Id, 1, token('duplicate'));
        Integer countBefore = [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id];
        Test.startTest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeResult> results = ServiceRequestDispatchOutcomeAction.getOutcome(
            new List<ServiceRequestDispatchOutcomeAction.OutcomeRequest>{ inputFor(requestRecord.Id), inputFor(requestRecord.Id) }
        );
        Test.stopTest();
        System.assertEquals(2, results.size(), 'Duplicate IDs must preserve one result per input row.');
        System.assertEquals(requestRecord.Id, results[0].serviceRequestId, 'First duplicate output must align with its input.');
        System.assertEquals(requestRecord.Id, results[1].serviceRequestId, 'Second duplicate output must align with its input.');
        System.assertEquals('ASSIGNMENT_FOUND', results[0].resultCode, 'First duplicate should report the visible assignment.');
        System.assertEquals('ASSIGNMENT_FOUND', results[1].resultCode, 'Second duplicate should report the same visible assignment.');
        System.assertEquals(countBefore, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id], 'Duplicate inputs must not create assignments.');
    }

    @IsTest
    static void multipleVisibleAssignmentsReturnCountWithoutSelectingOne() {
        Service_Request__c requestRecord = makeRequest('Multiple assignments');
        Technician__c technician = makeTechnician();
        insert HomeEaseTestDataFactory.newOpenAssignments(requestRecord.Id, technician.Id, 2, token('multiple'));
        Integer countBefore = [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id];
        Test.startTest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeResult> results = ServiceRequestDispatchOutcomeAction.getOutcome(
            new List<ServiceRequestDispatchOutcomeAction.OutcomeRequest>{ inputFor(requestRecord.Id) }
        );
        Test.stopTest();
        System.assertEquals('MULTIPLE_VISIBLE_ASSIGNMENTS', results[0].resultCode, 'Multiple rows must use the explicit multiple-assignment result.');
        System.assertEquals(2, results[0].visibleAssignmentCount, 'The action must report the exact visible assignment count.');
        System.assertEquals(true, results[0].assignmentFound, 'At least one visible assignment exists.');
        System.assertEquals(null, results[0].assignmentStatus, 'The action must not select an arbitrary status.');
        System.assertEquals(null, results[0].technicianName, 'The action must not select an arbitrary technician.');
        System.assertEquals(null, results[0].assignedOn, 'The action must not select an arbitrary timestamp.');
        System.assertEquals(countBefore, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id], 'The action must not alter existing assignments.');
    }

    @IsTest
    static void bulkTwoHundredRequestsReturnAlignedOutcomesWithoutChanges() {
        String key = token('bulk');
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(key);
        insert customer;
        String category = activeCategory();
        List<Service_Request__c> requestRecords = new List<Service_Request__c>();
        for (Integer indexValue = 0; indexValue < 200; indexValue++) {
            requestRecords.add(HomeEaseTestDataFactory.newRequest(
                customer.Id, category, 'Low', 'Assigned', 'Outcome bulk ' + indexValue + ' ' + key
            ));
        }
        insert requestRecords;

        List<ServiceRequestDispatchOutcomeAction.OutcomeRequest> inputs =
            new List<ServiceRequestDispatchOutcomeAction.OutcomeRequest>();
        for (Service_Request__c requestRecord : requestRecords) {
            inputs.add(inputFor(requestRecord.Id));
        }
        Set<Id> requestIds = new Map<Id, Service_Request__c>(requestRecords).keySet();
        Integer assignmentsBefore = [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c IN :requestIds];
        Integer requestsBefore = [SELECT COUNT() FROM Service_Request__c WHERE Id IN :requestIds];

        Test.startTest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeResult> results =
            ServiceRequestDispatchOutcomeAction.getOutcome(inputs);
        Test.stopTest();

        System.assertEquals(200, results.size(), 'A 200-request input batch must return exactly 200 outcomes.');
        for (Integer indexValue = 0; indexValue < results.size(); indexValue++) {
            System.assertEquals(requestRecords[indexValue].Id, results[indexValue].serviceRequestId,
                'Each bulk outcome must remain aligned with its input position.');
            System.assertEquals('NO_VISIBLE_ASSIGNMENT', results[indexValue].resultCode,
                'Each unassigned request must return the neutral no-visible-assignment result.');
        }
        System.assertEquals(assignmentsBefore,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c IN :requestIds],
            'Bulk outcome inspection must not create, delete, or change the assignment count.');
        System.assertEquals(requestsBefore,
            [SELECT COUNT() FROM Service_Request__c WHERE Id IN :requestIds],
            'Bulk outcome inspection must not create or delete Service Requests.');
    }

    @IsTest
    static void runAsCannotSeeUnsharedRequestOrAssignmentDetails() {
        String key = token('sharing');
        Profile dispatcherProfile = [
            SELECT Id FROM Profile WHERE Name = 'Standard Platform User' LIMIT 1
        ];
        User dispatcher = new User(
            Alias = 'outcome',
            Email = 'outcome.runas.' + key + '@example.test',
            EmailEncodingKey = 'UTF-8',
            IsActive = true,
            LastName = 'Outcome Viewer',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = dispatcherProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'outcome.runas.' + key + '@example.test'
        );
        insert dispatcher;
        PermissionSet accessSet = [
            SELECT Id FROM PermissionSet WHERE Name = 'Service_Technician_Access' LIMIT 1
        ];
        insert new PermissionSetAssignment(AssigneeId = dispatcher.Id, PermissionSetId = accessSet.Id);

        Service_Request__c requestRecord;
        Technician__c technician;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            requestRecord = makeRequest('Unshared request');
            technician = makeTechnician();
            insert HomeEaseTestDataFactory.newOpenAssignments(requestRecord.Id, technician.Id, 1, key);
        }
        Integer assignmentsBefore = [
            SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id
        ];

        Test.startTest();
        List<ServiceRequestDispatchOutcomeAction.OutcomeResult> results;
        System.runAs(dispatcher) {
            results = ServiceRequestDispatchOutcomeAction.getOutcome(
                new List<ServiceRequestDispatchOutcomeAction.OutcomeRequest>{ inputFor(requestRecord.Id) }
            );
        }
        Test.stopTest();

        System.assertEquals(1, results.size(), 'An inaccessible record input must still return one outcome.');
        System.assertEquals('REQUEST_NOT_ACCESSIBLE', results[0].resultCode,
            'An unshared Service Request must be reported without revealing its assignment.');
        System.assertEquals(null, results[0].assignmentStatus,
            'The inaccessible assignment status must not be exposed.');
        System.assertEquals(null, results[0].technicianName,
            'The inaccessible technician name must not be exposed.');
        System.assertEquals(assignmentsBefore,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :requestRecord.Id],
            'The security check must not change existing assignments.');
    }
}
