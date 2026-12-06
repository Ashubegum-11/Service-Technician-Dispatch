@IsTest(SeeAllData=false)
private class EpicCApprovalProcessTest {
    private static String activePicklistValue(Schema.DescribeFieldResult fieldDescribe) {
        for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        System.assert(false, 'Expected an active picklist value for ' + fieldDescribe.getName());
        return null;
    }

    private static Service_Expense__c createExpense(String name) {
        String token = name.replace(' ', '_').toLowerCase();
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(token);
        insert customer;

        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        Service_Request__c request = HomeEaseTestDataFactory.newRequest(
            customer.Id,
            category,
            'Low',
            'New',
            name + ' request'
        );
        insert request;

        User notificationTestUser = notificationTestUser();
        Work_Order__c workOrder = new Work_Order__c(
            Name = name + ' work order',
            Service_Request__c = request.Id,
            OwnerId = notificationTestUser.Id
        );
        insert workOrder;

        String expenseType = activePicklistValue(
            Schema.SObjectType.Service_Expense__c.fields.Expense_Type__c
        );
        String pendingStatus = 'Pending';

        Service_Expense__c expense = new Service_Expense__c(
            Name = name,
            Work_Order__c = workOrder.Id,
            Amount__c = 100,
            Expense_Date__c = Date.today(),
            Expense_Type__c = expenseType,
            Approval_Status__c = pendingStatus
        );
        insert expense;
        return expense;
    }

    private static User notificationTestUser() {
        List<User> existing = [
            SELECT Id
            FROM User
            WHERE Alias = 'tdisp' AND IsActive = true
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0];
        }
        String token = String.valueOf(DateTime.now().getTime()) +
            String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Standard User'
            LIMIT 1
        ];
        User testUser = new User(
            ProfileId = standardProfile.Id,
            Alias = 'tdisp',
            Email = 'tdisp-' + token + '@example.test',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Test Dispatcher',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'tdisp-' + token + '@example.test'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert testUser;
            PermissionSet dispatcherAccess = [
                SELECT Id
                FROM PermissionSet
                WHERE Name = 'Service_Technician_Access'
                LIMIT 1
            ];
            insert new PermissionSetAssignment(
                AssigneeId = testUser.Id,
                PermissionSetId = dispatcherAccess.Id
            );
        }
        return testUser;
    }

    private static Id submitExpense(Service_Expense__c expense) {
        Approval.ProcessSubmitRequest submitRequest = new Approval.ProcessSubmitRequest();
        submitRequest.setObjectId(expense.Id);
        Approval.ProcessResult submitResult = Approval.process(submitRequest);
        System.assertNotEquals(null, submitResult, 'Approval submission must return a process result.');
        System.assert(submitResult.isSuccess(), 'Expense submission failed: ' + String.valueOf(submitResult));

        ProcessInstance instance = [
            SELECT Id, Status
            FROM ProcessInstance
            WHERE TargetObjectId = :expense.Id
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        System.assertEquals('Pending', instance.Status, 'Submitted expense should be Pending.');
        assertRecordLocked(
            expense.Id,
            'A pending Service Expense must remain locked while approval is in progress.'
        );
        return instance.Id;
    }

    private static void assertRecordLocked(Id expenseId, String assertionMessage) {
        Database.SaveResult updateResult;
        System.runAs(notificationTestUser()) {
            updateResult = Database.update(
                new Service_Expense__c(Id = expenseId, Amount__c = 101),
                false
            );
        }
        System.assertEquals(false, updateResult.isSuccess(), assertionMessage);
        Boolean lockedErrorFound = false;
        for (Database.Error error : updateResult.getErrors()) {
            if (String.valueOf(error.getStatusCode()) == 'ENTITY_IS_LOCKED') {
                lockedErrorFound = true;
            }
        }
        System.assert(
            lockedErrorFound,
            'A locked expense update must fail with ENTITY_IS_LOCKED.'
        );
    }

    private static void assertRecordUnlocked(Id expenseId, String assertionMessage) {
        Database.SaveResult updateResult;
        System.runAs(notificationTestUser()) {
            updateResult = Database.update(
                new Service_Expense__c(Id = expenseId, Amount__c = 101),
                false
            );
        }
        System.assertEquals(true, updateResult.isSuccess(), assertionMessage);
    }

    private static Id getWorkItem(Id processInstanceId) {
        ProcessInstanceWorkitem workItem = [
            SELECT Id, ProcessInstanceId
            FROM ProcessInstanceWorkitem
            WHERE ProcessInstanceId = :processInstanceId
            LIMIT 1
        ];
        return workItem.Id;
    }

    @IsTest
    static void approvalSetsExpenseApproved() {
        Service_Expense__c expense = createExpense('Approval approve test');
        Id instanceId = submitExpense(expense);

        Approval.ProcessWorkitemRequest firstAction =
            new Approval.ProcessWorkitemRequest();
        firstAction.setWorkitemId(getWorkItem(instanceId));
        firstAction.setAction('Approve');
        Approval.ProcessResult firstResult = Approval.process(firstAction);
        System.assert(firstResult.isSuccess(), String.valueOf(firstResult.getErrors()));

        Approval.ProcessWorkitemRequest finalAction =
            new Approval.ProcessWorkitemRequest();
        finalAction.setWorkitemId(getWorkItem(instanceId));
        finalAction.setAction('Approve');
        Approval.ProcessResult finalResult = Approval.process(finalAction);
        System.assert(finalResult.isSuccess(), String.valueOf(finalResult.getErrors()));

        expense = [
            SELECT Id, Approval_Status__c
            FROM Service_Expense__c
            WHERE Id = :expense.Id
        ];
        System.assertEquals('Approved', expense.Approval_Status__c);
        assertRecordLocked(
            expense.Id,
            'The configured final approval action must keep the expense locked.'
        );
    }

    @IsTest
    static void rejectionSetsExpenseRejected() {
        Service_Expense__c expense = createExpense('Approval reject test');
        Id instanceId = submitExpense(expense);

        Approval.ProcessWorkitemRequest firstAction =
            new Approval.ProcessWorkitemRequest();
        firstAction.setWorkitemId(getWorkItem(instanceId));
        firstAction.setAction('Approve');
        Approval.ProcessResult firstResult = Approval.process(firstAction);
        System.assert(firstResult.isSuccess(), String.valueOf(firstResult.getErrors()));

        Approval.ProcessWorkitemRequest finalAction =
            new Approval.ProcessWorkitemRequest();
        finalAction.setWorkitemId(getWorkItem(instanceId));
        finalAction.setAction('Reject');
        Approval.ProcessResult finalResult = Approval.process(finalAction);
        System.assert(finalResult.isSuccess(), String.valueOf(finalResult.getErrors()));

        expense = [
            SELECT Id, Approval_Status__c
            FROM Service_Expense__c
            WHERE Id = :expense.Id
        ];
        System.assertEquals('Rejected', expense.Approval_Status__c);
        assertRecordUnlocked(
            expense.Id,
            'The configured final rejection action must unlock the expense.'
        );
    }
}
