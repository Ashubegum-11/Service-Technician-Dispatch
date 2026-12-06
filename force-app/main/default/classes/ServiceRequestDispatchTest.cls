@IsTest(SeeAllData=false)
private class ServiceRequestDispatchTest {
    private static Integer serialNumber = 0;

    @testSetup
    static void setupSharedCustomer() {
        insert HomeEaseTestDataFactory.newCustomer('Shared');
    }

    private static String uniqueToken() {
        serialNumber++;
        return String.valueOf(DateTime.now().getTime()) + '_' + String.valueOf(serialNumber);
    }

    private static String activePicklistValue(Schema.DescribeFieldResult fieldDescribe) {
        for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        System.assert(false, 'Expected an active picklist value for ' + fieldDescribe.getName());
        return null;
    }

    private static Customer__c createCustomer() {
        return [
            SELECT Id, Name
            FROM Customer__c
            WHERE Name = 'Dispatch Test Customer Shared'
            LIMIT 1
        ];
    }

    private static Technician__c createTechnician(String availability) {
        String token = uniqueToken();
        Technician__c technician = HomeEaseTestDataFactory.newTechnician(token, availability);
        Database.insert(technician, AccessLevel.SYSTEM_MODE);
        return technician;
    }

    private static Skill__c createActiveSkill(String category) {
        Skill__c skill = HomeEaseTestDataFactory.newActiveSkill(category);
        insert skill;
        return skill;
    }

    private static void linkTechnician(Id technicianId, Id skillId, String skillLevel) {
        insert HomeEaseTestDataFactory.newTechnicianSkill(technicianId, skillId, skillLevel);
    }

    private static Service_Request__c createRequest(
        Id customerId, String category, String priority, String status, String label
    ) {
        Service_Request__c request = HomeEaseTestDataFactory.newRequest(
            customerId, category, priority, status, label
        );
        insert request;
        return request;
    }

    private static void createOpenAssignments(Id requestId, Id technicianId, Integer count) {
        List<Job_Assignment__c> assignments = HomeEaseTestDataFactory.newOpenAssignments(
            requestId, technicianId, count, uniqueToken()
        );
        if (!assignments.isEmpty()) {
            insert assignments;
        }
    }

    @IsTest
    static void standardStrategySelectsLowestWorkload() {
        Customer__c customer = createCustomer();
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
        Skill__c skill = createActiveSkill(category);
        Technician__c busy = createTechnician('Available');
        Technician__c free = createTechnician('Available');
        linkTechnician(busy.Id, skill.Id, 'Intermediate');
        linkTechnician(free.Id, skill.Id, 'Intermediate');
        Service_Request__c workloadRequest = createRequest(customer.Id, category, 'Low', null, 'Workload seed');
        createOpenAssignments(workloadRequest.Id, busy.Id, 2);
        Service_Request__c target = createRequest(customer.Id, category, 'Low', null, 'Standard target');

        Test.startTest();
        Map<Id, Id> selected = new StandardDispatchStrategy().selectTechnicians(new List<Service_Request__c>{ target });
        Test.stopTest();

        System.assertEquals(free.Id, selected.get(target.Id), 'Standard dispatch should choose the eligible technician with fewer open assignments.');
    }

    @IsTest
    static void urgentStrategyRanksSkillThenWorkload() {
        Customer__c customer = createCustomer();
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
        Skill__c skill = createActiveSkill(category);
        Technician__c expertBusy = createTechnician('Available');
        Technician__c expertLessBusy = createTechnician('Available');
        Technician__c beginner = createTechnician('Available');
        linkTechnician(expertBusy.Id, skill.Id, 'Expert');
        linkTechnician(expertLessBusy.Id, skill.Id, 'Expert');
        linkTechnician(beginner.Id, skill.Id, 'Beginner');
        Service_Request__c workloadRequest = createRequest(customer.Id, category, 'Low', null, 'Urgent workload seed');
        createOpenAssignments(workloadRequest.Id, expertBusy.Id, 3);
        createOpenAssignments(workloadRequest.Id, expertLessBusy.Id, 1);
        Service_Request__c target = createRequest(customer.Id, category, 'Urgent', null, 'Urgent target');

        Test.startTest();
        Map<Id, Id> selected = new UrgentDispatchStrategy().selectTechnicians(new List<Service_Request__c>{ target });
        Test.stopTest();

        System.assertEquals(expertLessBusy.Id, selected.get(target.Id), 'Urgent dispatch should prefer Expert skill, then the Expert technician with lower workload over a less skilled technician.');
    }

    @IsTest
    static void noEligibleTechnicianCreatesNoAssignment() {
        Customer__c customer = createCustomer();
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
        Service_Request__c request = new Service_Request__c(
            Name = 'No eligible technician', Customer__c = customer.Id,
            Service_Category__c = category, Priority__c = 'Low', Request_Status__c = 'New'
        );

        Test.startTest();
        insert request;
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :request.Id], 'The after-insert handler must not create an assignment when no eligible technician is linked to the category.');
    }

    @IsTest
    static void triggerProcessesTwoHundredRequests() {
        Customer__c customer = createCustomer();
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
        Skill__c skill = createActiveSkill(category);
        Technician__c technician = createTechnician('Available');
        linkTechnician(technician.Id, skill.Id, 'Intermediate');
        List<Service_Request__c> requests = new List<Service_Request__c>();
        for (Integer i = 0; i < 200; i++) {
            requests.add(new Service_Request__c(
                Name = 'Bulk dispatch request ' + i,
                Customer__c = customer.Id,
                Service_Category__c = category,
                Priority__c = 'Low',
                Request_Status__c = 'New'
            ));
        }

        Test.startTest();
        insert requests;
        Test.stopTest();

        Set<Id> requestIds = new Map<Id, Service_Request__c>(requests).keySet();
        List<Job_Assignment__c> created = [
            SELECT Id, Service_Request__c, Technician__c, Assignment_Status__c
            FROM Job_Assignment__c WHERE Service_Request__c IN :requestIds
        ];
        System.assertEquals(200, created.size(), 'The trigger should create one assignment for each of the 200 eligible requests.');
        for (Job_Assignment__c assignment : created) {
            System.assertEquals(technician.Id, assignment.Technician__c, 'Each bulk-created assignment should use the sole eligible technician.');
            System.assertEquals('Assigned', assignment.Assignment_Status__c, 'Each bulk-created assignment should start in Assigned status.');
        }

        // The after-save Flow on Job Assignment must bulk-update each parent request.
        List<Service_Request__c> flowedRequests = [
            SELECT Id, Request_Status__c
            FROM Service_Request__c
            WHERE Id IN :requestIds
        ];
        System.assertEquals(200, flowedRequests.size(), 'All 200 parent requests should remain available after the Flow updates.');
        for (Service_Request__c flowedRequest : flowedRequests) {
            System.assertEquals(
                'Assigned',
                flowedRequest.Request_Status__c,
                'The after-save assignment Flow should set every parent request to Assigned in bulk.'
            );
        }
    }

    @IsTest
    static void selectorUsesConfiguredMetadataStrategies() {
        Test.startTest();
        IServiceRequestDispatchStrategy standardStrategy = DispatchSelector.getStrategy('Low');
        IServiceRequestDispatchStrategy urgentStrategy = DispatchSelector.getStrategy('Urgent');
        Test.stopTest();

        System.assert(standardStrategy instanceof StandardDispatchStrategy, 'The active Low metadata configuration should select StandardDispatchStrategy.');
        System.assert(urgentStrategy instanceof UrgentDispatchStrategy, 'The active Urgent metadata configuration should select UrgentDispatchStrategy.');
    }

    @IsTest
    static void nullAndEmptyInputsAreHandledSafely() {
        Test.startTest();
        Map<Id, Id> standardNull = new StandardDispatchStrategy().selectTechnicians(null);
        Map<Id, Id> standardEmpty = new StandardDispatchStrategy().selectTechnicians(new List<Service_Request__c>());
        Map<Id, Id> urgentNull = new UrgentDispatchStrategy().selectTechnicians(null);
        Map<Id, Id> urgentEmpty = new UrgentDispatchStrategy().selectTechnicians(new List<Service_Request__c>());
        Map<Id, Integer> countsNull = TechnicianLoadService.getOpenAssignmentCounts(null);
        Map<Id, Integer> countsEmpty = TechnicianLoadService.getOpenAssignmentCounts(new Set<Id>());
        ServiceRequestDispatchHandler.handleAfterInsert(null);
        ServiceRequestDispatchHandler.handleAfterInsert(new List<Service_Request__c>());
        IServiceRequestDispatchStrategy nullPriority = DispatchSelector.getStrategy(null);
        Test.stopTest();

        System.assertEquals(0, standardNull.size(), 'Standard strategy should return an empty map for null input.');
        System.assertEquals(0, standardEmpty.size(), 'Standard strategy should return an empty map for empty input.');
        System.assertEquals(0, urgentNull.size(), 'Urgent strategy should return an empty map for null input.');
        System.assertEquals(0, urgentEmpty.size(), 'Urgent strategy should return an empty map for empty input.');
        System.assertEquals(0, countsNull.size(), 'Load service should return an empty map for null technician IDs.');
        System.assertEquals(0, countsEmpty.size(), 'Load service should return an empty map for empty technician IDs.');
        System.assert(nullPriority instanceof StandardDispatchStrategy, 'Null priority should use StandardDispatchStrategy.');
    }

    @IsTest
    static void unconfiguredPrioritiesUseStandardStrategy() {
        Test.startTest();
        IServiceRequestDispatchStrategy medium = DispatchSelector.getStrategy('Medium');
        IServiceRequestDispatchStrategy high = DispatchSelector.getStrategy('High');
        IServiceRequestDispatchStrategy blank = DispatchSelector.getStrategy('');
        IServiceRequestDispatchStrategy spaces = DispatchSelector.getStrategy('   ');
        Test.stopTest();

        System.assert(medium instanceof StandardDispatchStrategy, 'Unconfigured Medium priority should default to StandardDispatchStrategy.');
        System.assert(high instanceof StandardDispatchStrategy, 'Unconfigured High priority should default to StandardDispatchStrategy.');
        System.assert(blank instanceof StandardDispatchStrategy, 'Blank priority should default to StandardDispatchStrategy.');
        System.assert(spaces instanceof StandardDispatchStrategy, 'Whitespace priority should default to StandardDispatchStrategy.');
    }

    @IsTest
    static void selectorInstantiationValidationPaths() {
        Boolean blankThrown = false;
        try {
            DispatchSelector.instantiateStrategy('');
        } catch (DispatchSelector.DispatchSelectorException ex) {
            blankThrown = true;
            System.assert(ex.getMessage().contains('does not specify'), 'Blank class name should report missing Strategy_Class_Name__c.');
        }
        System.assert(blankThrown, 'Expected DispatchSelectorException for a blank strategy class name.');

        Boolean missingThrown = false;
        try {
            DispatchSelector.instantiateStrategy('DefinitelyMissingDispatchStrategy');
        } catch (DispatchSelector.DispatchSelectorException ex) {
            missingThrown = true;
            System.assert(ex.getMessage().contains('was not found'), 'Unknown class name should report that the configured strategy was not found.');
        }
        System.assert(missingThrown, 'Expected DispatchSelectorException for a nonexistent strategy class.');

        Boolean interfaceThrown = false;
        try {
            DispatchSelector.instantiateStrategy('TechnicianLoadService');
        } catch (DispatchSelector.DispatchSelectorException ex) {
            interfaceThrown = true;
            System.assert(ex.getMessage().contains('does not implement'), 'Non-strategy class should report the interface validation failure.');
        }
        System.assert(interfaceThrown, 'Expected DispatchSelectorException when the configured class does not implement the strategy interface.');

        IServiceRequestDispatchStrategy valid = DispatchSelector.instantiateStrategy('StandardDispatchStrategy');
        System.assert(valid instanceof StandardDispatchStrategy, 'A valid concrete strategy should instantiate and pass interface validation.');
    }

    @IsTest
    static void invalidStrategyConfigurationAddsErrorToServiceRequest() {
        Customer__c customer = createCustomer();
        Service_Request__c request = new Service_Request__c(
            Name = 'Invalid strategy configuration test',
            Customer__c = customer.Id,
            Service_Category__c = activePicklistValue(
                Schema.SObjectType.Service_Request__c.fields.Service_Category__c
            ),
            Priority__c = 'Low',
            Request_Status__c = 'New'
        );
        ServiceRequestDispatchHandler.dispatchEnabledOverride = true;
        DispatchSelector.strategyClassNameOverride = 'DefinitelyMissingDispatchStrategy';
        try {
            Test.startTest();
            Database.SaveResult result = Database.insert(request, false);
            Test.stopTest();

            System.assertEquals(false, result.isSuccess(),
                'The request must not be saved when its dispatch strategy configuration is invalid.');
            System.assert(!result.getErrors().isEmpty(),
                'The failed insert should contain a record-level addError result.');
            System.assert(
                result.getErrors()[0].getMessage().contains('strategy configuration is invalid'),
                'The addError should explain that the dispatch strategy configuration is invalid.'
            );
        } finally {
            DispatchSelector.strategyClassNameOverride = null;
            ServiceRequestDispatchHandler.dispatchEnabledOverride = null;
            ServiceRequestDispatchHandler.isExecuting = false;
        }
    }


    @IsTest
    static void dispatchDisabledCreatesNoAssignment() {
        ServiceRequestDispatchHandler.dispatchEnabledOverride = false;
        try {
            Customer__c customer = createCustomer();
            String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
            Skill__c skill = createActiveSkill(category);
            Technician__c technician = createTechnician('Available');
            linkTechnician(technician.Id, skill.Id, 'Intermediate');
            Service_Request__c request = createRequest(customer.Id, category, 'Low', 'New', 'Dispatch disabled target');

            System.assertEquals(0, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :request.Id],
                'Disabled dispatch must not create an automatic assignment.');
        } finally {
            ServiceRequestDispatchHandler.dispatchEnabledOverride = null;
        }
    }

    @IsTest
    static void dispatchEnabledCreatesAssignment() {
        ServiceRequestDispatchHandler.dispatchEnabledOverride = true;
        try {
            Customer__c customer = createCustomer();
            String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
            Skill__c skill = createActiveSkill(category);
            Technician__c technician = createTechnician('Available');
            linkTechnician(technician.Id, skill.Id, 'Intermediate');
            Service_Request__c request = createRequest(customer.Id, category, 'Low', 'New', 'Dispatch enabled target');

            List<Job_Assignment__c> assignments = [
                SELECT Id, Technician__c, Assignment_Status__c
                FROM Job_Assignment__c WHERE Service_Request__c = :request.Id
            ];
            System.assertEquals(1, assignments.size(), 'Enabled dispatch must create one automatic assignment.');
            System.assertEquals(technician.Id, assignments[0].Technician__c, 'Assignment should use the eligible technician.');
            System.assertEquals('Assigned', assignments[0].Assignment_Status__c, 'Automatic assignment should start as Assigned.');
        } finally {
            ServiceRequestDispatchHandler.dispatchEnabledOverride = null;
        }
    }

    @IsTest
    static void recursionGuardPreventsAnotherAssignment() {
        ServiceRequestDispatchHandler.dispatchEnabledOverride = false;
        Service_Request__c request;
        try {
            Customer__c customer = createCustomer();
            String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
            request = createRequest(customer.Id, category, 'Low', 'New', 'Recursion guard target');
            ServiceRequestDispatchHandler.dispatchEnabledOverride = true;
            ServiceRequestDispatchHandler.isExecuting = true;
            ServiceRequestDispatchHandler.handleAfterInsert(new List<Service_Request__c>{ request });

            System.assertEquals(0, [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :request.Id],
                'The recursion guard must prevent duplicate dispatch work.');
        } finally {
            ServiceRequestDispatchHandler.isExecuting = false;
            ServiceRequestDispatchHandler.dispatchEnabledOverride = null;
        }
    }

    @IsTest
    static void recursionGuardResetsAfterNormalInvocation() {
        ServiceRequestDispatchHandler.dispatchEnabledOverride = false;
        try {
            Customer__c customer = createCustomer();
            String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
            Service_Request__c request = createRequest(customer.Id, category, 'Low', 'New', 'Guard reset target');
            ServiceRequestDispatchHandler.handleAfterInsert(new List<Service_Request__c>{ request });
            System.assertEquals(false, ServiceRequestDispatchHandler.isExecuting,
                'The recursion guard must reset after a normal handler invocation.');
        } finally {
            ServiceRequestDispatchHandler.isExecuting = false;
            ServiceRequestDispatchHandler.dispatchEnabledOverride = null;
        }
    }
    

    @IsTest
    static void dispatchCreatesAssignmentInRunAsContext() {
        String token = uniqueToken();
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Standard User'
            LIMIT 1
        ];
        User dispatchUser = new User(
            Alias = 'disprun',
            Email = 'dispatch.runas.' + token + '@example.test',
            EmailEncodingKey = 'UTF-8',
            IsActive = true,
            LastName = 'Dispatch RunAs',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'dispatch.runas.' + token + '@example.test'
        );
        insert dispatchUser;
                List<PermissionSet> dispatchPermissionSets = [SELECT Id FROM PermissionSet WHERE Name = 'Service_Technician_Access' LIMIT 1];
        System.assertEquals(1, dispatchPermissionSets.size(), 'Required permission set Service_Technician_Access was not found.');
        insert new PermissionSetAssignment(AssigneeId = dispatchUser.Id, PermissionSetId = dispatchPermissionSets[0].Id);


        ServiceRequestDispatchHandler.dispatchEnabledOverride = true;
        try {
            System.runAs(dispatchUser) {
                Customer__c customer = HomeEaseTestDataFactory.newCustomer(uniqueToken());
                insert customer;
                String category = activePicklistValue(
                    Schema.SObjectType.Service_Request__c.fields.Service_Category__c
                );
                Skill__c skill = createActiveSkill(category);
                Technician__c technician = createTechnician('Available');
                linkTechnician(technician.Id, skill.Id, 'Intermediate');
                Service_Request__c request = createRequest(
                    customer.Id, category, 'Low', 'New', 'RunAs dispatch target'
                );

                List<Job_Assignment__c> assignments = [
                    SELECT Id, Technician__c, Assignment_Status__c
                    FROM Job_Assignment__c
                    WHERE Service_Request__c = :request.Id
                ];
                System.assertEquals(1, assignments.size(), 'Dispatch should create an assignment in the run-as context.');
                System.assertEquals(technician.Id, assignments[0].Technician__c, 'The assignment should use the test technician.');
                System.assertEquals('Assigned', assignments[0].Assignment_Status__c, 'The assignment should start as Assigned.');
            }
        } finally {
            ServiceRequestDispatchHandler.dispatchEnabledOverride = null;
            ServiceRequestDispatchHandler.isExecuting = false;
        }
    }


    @IsTest
    static void dispatchAuditQueueableRunsWithoutChangingDispatchData() {
        Customer__c customer = createCustomer();
        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        Service_Request__c request = createRequest(
            customer.Id, category, 'Low', null, 'Dispatch audit target'
        );

        System.assertEquals(
            0,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :request.Id],
            'The audit-only request should not have an automatic assignment.'
        );

        Test.startTest();
        Id jobId = System.enqueueJob(
            new DispatchAuditQueueable(new Set<Id>{ request.Id })
        );
        Test.stopTest();

        AsyncApexJob auditJob = [
            SELECT Status, NumberOfErrors
            FROM AsyncApexJob
            WHERE Id = :jobId
        ];
        System.assertEquals('Completed', auditJob.Status, 'The dispatch audit job should complete.');
        System.assertEquals(0, auditJob.NumberOfErrors, 'The dispatch audit job should finish without errors.');

        Service_Request__c auditedRequest = [
            SELECT Id, Name, Request_Status__c, Priority__c, Service_Category__c
            FROM Service_Request__c
            WHERE Id = :request.Id
        ];
        System.assertEquals(request.Name, auditedRequest.Name, 'The audit job must not change request data.');
        System.assertEquals(request.Request_Status__c, auditedRequest.Request_Status__c, 'The audit job must leave request status unchanged.');
        System.assertEquals(
            0,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Service_Request__c = :request.Id],
            'The audit job must not create or modify dispatch assignments.'
        );
    }
}