@IsTest(SeeAllData=false)
private class EpicCValidationRuleTest {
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
    static void serviceRequestPastDatePositiveAndNegativeCoverage() {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer('validation');
        insert customer;

        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        Service_Request__c futureRequest = HomeEaseTestDataFactory.newRequest(
            customer.Id,
            category,
            'Low',
            'New',
            'Future preferred-date request'
        );
        futureRequest.Preferred_Service_Date__c = Date.today().addDays(30);
        insert futureRequest;

        Boolean pastInsertRejected = false;
        try {
            Service_Request__c pastRequest = HomeEaseTestDataFactory.newRequest(
                customer.Id,
                category,
                'Low',
                'New',
                'Past preferred-date request'
            );
            pastRequest.Preferred_Service_Date__c = Date.today().addDays(-1);
            insert pastRequest;
        } catch (DmlException error) {
            pastInsertRejected = error.getMessage().contains(
                'Preferred Service Date cannot be in the past'
            );
        }
        System.assert(pastInsertRejected, 'A past preferred date must be rejected on insert.');

        Boolean pastUpdateRejected = false;
        try {
            futureRequest.Preferred_Service_Date__c = Date.today().addDays(-1);
            update futureRequest;
        } catch (DmlException error) {
            pastUpdateRejected = error.getMessage().contains(
                'Preferred Service Date cannot be in the past'
            );
        }
        System.assert(pastUpdateRejected, 'A past preferred date must be rejected on update.');
    }

    @IsTest
    static void unrelatedUpdateAllowsLegacyPastDate() {
        String token = String.valueOf(DateTime.now().getTime()) + '.' +
            String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        User bypassUser = new User(
            ProfileId = UserInfo.getProfileId(),
            Alias = 'pastdate',
            Email = 'past-date-bypass-' + token + '@example.test',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Past Date Bypass',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'past-date-bypass-' + token + '@example.test'
        );
        User ordinaryUser = new User(
            ProfileId = UserInfo.getProfileId(),
            Alias = 'pastedit',
            Email = 'past-date-ordinary-' + token + '@example.test',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Past Date Ordinary',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'past-date-ordinary-' + token + '@example.test'
        );

        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert new List<User>{ bypassUser, ordinaryUser };
            PermissionSet bypassPermissionSet = [
                SELECT Id
                FROM PermissionSet
                WHERE Name = 'HomeEase_Validation_Rule_Bypass'
                AND IsOwnedByProfile = false
                LIMIT 1
            ];
            insert new PermissionSetAssignment(
                AssigneeId = bypassUser.Id,
                PermissionSetId = bypassPermissionSet.Id
            );
        }

        Service_Request__c legacyRequest;
        System.runAs(bypassUser) {
            Customer__c customer = HomeEaseTestDataFactory.newCustomer('legacy-past-date');
            insert customer;
            legacyRequest = new Service_Request__c(
                Name = 'Legacy past-date request',
                Customer__c = customer.Id,
                Service_Category__c = category,
                Priority__c = 'Low',
                Request_Status__c = 'New',
                Preferred_Service_Date__c = Date.today().addDays(-1)
            );
            insert legacyRequest;
        }

        Test.startTest();
        System.runAs(ordinaryUser) {
            update new Service_Request__c(
                Id = legacyRequest.Id,
                Name = 'Legacy request unrelated update'
            );
        }
        Test.stopTest();

        Service_Request__c savedRequest = [
            SELECT Name, Preferred_Service_Date__c
            FROM Service_Request__c
            WHERE Id = :legacyRequest.Id
        ];
        System.assertEquals(
            'Legacy request unrelated update',
            savedRequest.Name,
            'An unrelated edit to a legacy past-dated request must remain allowed.'
        );
        System.assertEquals(
            Date.today().addDays(-1),
            savedRequest.Preferred_Service_Date__c,
            'The unrelated edit must not change the legacy preferred service date.'
        );
    }

    @IsTest
    static void serviceExpenseNegativeAndPositiveAmountCoverage() {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer('expense-validation');
        insert customer;

        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        Service_Request__c request = HomeEaseTestDataFactory.newRequest(
            customer.Id,
            category,
            'Low',
            'New',
            'Expense validation request'
        );
        insert request;

        Work_Order__c workOrder = new Work_Order__c(
            Name = 'Expense validation work order',
            Service_Request__c = request.Id
        );
        insert workOrder;

        String expenseType = activePicklistValue(
            Schema.SObjectType.Service_Expense__c.fields.Expense_Type__c
        );
        String approvalStatus = activePicklistValue(
            Schema.SObjectType.Service_Expense__c.fields.Approval_Status__c
        );

        Boolean negativeRejected = false;
        try {
            insert new Service_Expense__c(
                Name = 'Negative expense',
                Work_Order__c = workOrder.Id,
                Amount__c = -1,
                Expense_Date__c = Date.today(),
                Expense_Type__c = expenseType,
                Approval_Status__c = approvalStatus
            );
        } catch (DmlException error) {
            negativeRejected = error.getMessage().contains(
                'Expense Amount must be greater than zero'
            );
        }
        System.assert(negativeRejected, 'A negative expense amount must be rejected.');

        Service_Expense__c positiveExpense = new Service_Expense__c(
            Name = 'Positive expense',
            Work_Order__c = workOrder.Id,
            Amount__c = 25,
            Expense_Date__c = Date.today(),
            Expense_Type__c = expenseType,
            Approval_Status__c = approvalStatus
        );
        insert positiveExpense;

        System.assertNotEquals(
            null,
            positiveExpense.Id,
            'A positive expense amount must remain allowed.'
        );
    }

    @IsTest
    static void completedRequestCannotBeReopened() {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer('completed-status');
        insert customer;
        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        Service_Request__c request = HomeEaseTestDataFactory.newRequest(
            customer.Id,
            category,
            'Low',
            'Completed',
            'Completed status request'
        );
        insert request;

        Boolean reopenRejected = false;
        try {
            request.Request_Status__c = 'New';
            update request;
        } catch (DmlException error) {
            reopenRejected = error.getMessage().contains(
                'A completed Service Request cannot be reopened.'
            );
        }
        System.assert(reopenRejected, 'A completed request must not reopen.');
    }

    @IsTest
    static void postalCodePositiveAndNegativeCoverage() {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer('postal');
        insert customer;
        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );

        Service_Request__c validRequest = HomeEaseTestDataFactory.newRequest(
            customer.Id,
            category,
            'Low',
            'New',
            'Valid postal request'
        );
        validRequest.Service_Postal_Code__c = '500081';
        insert validRequest;

        Boolean invalidRejected = false;
        try {
            Service_Request__c invalidRequest = HomeEaseTestDataFactory.newRequest(
                customer.Id,
                category,
                'Low',
                'New',
                'Invalid postal request'
            );
            invalidRequest.Service_Postal_Code__c = '!!';
            insert invalidRequest;
        } catch (DmlException error) {
            invalidRejected = error.getMessage().contains(
                'Enter a valid postal code'
            );
        }
        System.assert(invalidRejected, 'An invalid postal code must be rejected.');
    }

    @IsTest
    static void expenseCannotBeAddedToCancelledWorkOrder() {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer('cancelled-expense');
        insert customer;
        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        Service_Request__c request = HomeEaseTestDataFactory.newRequest(
            customer.Id,
            category,
            'Low',
            'New',
            'Cancelled expense request'
        );
        insert request;

        Work_Order__c workOrder = new Work_Order__c(
            Name = 'Cancelled expense work order',
            Service_Request__c = request.Id,
            Work_Order_Status__c = 'Cancelled'
        );
        insert workOrder;

        Boolean crossObjectRejected = false;
        try {
            insert new Service_Expense__c(
                Name = 'Cancelled work order expense',
                Work_Order__c = workOrder.Id,
                Amount__c = 10,
                Expense_Date__c = Date.today(),
                Expense_Type__c = activePicklistValue(
                    Schema.SObjectType.Service_Expense__c.fields.Expense_Type__c
                ),
                Approval_Status__c = 'Not Submitted'
            );
        } catch (DmlException error) {
            crossObjectRejected = error.getMessage().contains(
                'A Service Expense cannot be added to a cancelled Work Order.'
            );
        }
        System.assert(
            crossObjectRejected,
            'A cross-object validation must reject expenses on cancelled work orders.'
        );
    }

    private static Service_Request__c createValidationParentRequest(String token) {
        Customer__c customer = HomeEaseTestDataFactory.newCustomer(token);
        insert customer;
        String category = activePicklistValue(
            Schema.SObjectType.Service_Request__c.fields.Service_Category__c
        );
        Service_Request__c requestRecord = HomeEaseTestDataFactory.newRequest(
            customer.Id,
            category,
            'Low',
            'Completed',
            'Validation parent ' + token
        );
        insert requestRecord;
        return requestRecord;
    }

    private static void assertValidationFailure(
        Database.SaveResult result, String expectedMessage
    ) {
        System.assertEquals(false, result.isSuccess(), 'The invalid value must be rejected.');
        Boolean expectedErrorFound = false;
        for (Database.Error error : result.getErrors()) {
            if (String.valueOf(error.getStatusCode()) == 'FIELD_CUSTOM_VALIDATION_EXCEPTION' &&
                error.getMessage().contains(expectedMessage)) {
                expectedErrorFound = true;
            }
        }
        System.assert(
            expectedErrorFound,
            'Expected FIELD_CUSTOM_VALIDATION_EXCEPTION containing: ' + expectedMessage
        );
    }

    @IsTest
    static void appointmentEndMustBeLaterThanStart() {
        Service_Request__c requestRecord = createValidationParentRequest('appointment-rule');
        Technician__c technician = HomeEaseTestDataFactory.newTechnician(
            'appointment-rule',
            activePicklistValue(
                Schema.SObjectType.Technician__c.fields.Availability_Status__c
            )
        );
        insert technician;

        DateTime appointmentStart = DateTime.newInstance(2026, 12, 10, 9, 0, 0);
        DateTime appointmentEnd = DateTime.newInstance(2026, 12, 10, 10, 0, 0);
        Job_Assignment__c assignment = new Job_Assignment__c(
            Name = 'Valid appointment validation record',
            Service_Request__c = requestRecord.Id,
            Technician__c = technician.Id,
            Assignment_Status__c = 'Proposed',
            Appointment_Start__c = appointmentStart,
            Appointment_End__c = appointmentEnd
        );
        insert assignment;
        System.assertNotEquals(null, assignment.Id, 'A later appointment end must be accepted.');

        Database.SaveResult invalidUpdate = Database.update(
            new Job_Assignment__c(
                Id = assignment.Id,
                Appointment_End__c = appointmentStart
            ),
            false
        );
        assertValidationFailure(
            invalidUpdate,
            'Appointment End must be later than Appointment Start'
        );

        Job_Assignment__c unchangedAssignment = [
            SELECT Appointment_End__c
            FROM Job_Assignment__c
            WHERE Id = :assignment.Id
        ];
        System.assertEquals(
            appointmentEnd,
            unchangedAssignment.Appointment_End__c,
            'The rejected update must leave the valid appointment end unchanged.'
        );
    }

    @IsTest
    static void completionTimeMustBeLaterThanArrival() {
        Service_Request__c requestRecord = createValidationParentRequest('completion-rule');
        DateTime arrival = DateTime.newInstance(2026, 12, 10, 9, 0, 0);
        DateTime completion = DateTime.newInstance(2026, 12, 10, 10, 0, 0);
        Work_Order__c workOrder = new Work_Order__c(
            Name = 'Valid completion validation record',
            Service_Request__c = requestRecord.Id,
            Arrival_Time__c = arrival,
            Completion_Time__c = completion,
            Labor_Hours__c = 1.5
        );
        insert workOrder;
        System.assertNotEquals(null, workOrder.Id, 'A completion time after arrival must be accepted.');

        Database.SaveResult invalidUpdate = Database.update(
            new Work_Order__c(
                Id = workOrder.Id,
                Completion_Time__c = arrival
            ),
            false
        );
        assertValidationFailure(
            invalidUpdate,
            'Completion Time must be later than Arrival Time'
        );

        Work_Order__c unchangedWorkOrder = [
            SELECT Completion_Time__c
            FROM Work_Order__c
            WHERE Id = :workOrder.Id
        ];
        System.assertEquals(
            completion,
            unchangedWorkOrder.Completion_Time__c,
            'The rejected update must leave the valid completion time unchanged.'
        );
    }

    @IsTest
    static void laborHoursCannotBeNegative() {
        Service_Request__c requestRecord = createValidationParentRequest('labor-rule');
        Work_Order__c workOrder = new Work_Order__c(
            Name = 'Valid labor validation record',
            Service_Request__c = requestRecord.Id,
            Labor_Hours__c = 1.5
        );
        insert workOrder;
        System.assertNotEquals(null, workOrder.Id, 'Nonnegative labor hours must be accepted.');

        Database.SaveResult invalidUpdate = Database.update(
            new Work_Order__c(
                Id = workOrder.Id,
                Labor_Hours__c = -0.5
            ),
            false
        );
        assertValidationFailure(
            invalidUpdate,
            'Labor Hours cannot be negative'
        );

        Work_Order__c unchangedWorkOrder = [
            SELECT Labor_Hours__c
            FROM Work_Order__c
            WHERE Id = :workOrder.Id
        ];
        System.assertEquals(
            1.5,
            unchangedWorkOrder.Labor_Hours__c,
            'The rejected update must leave the valid labor hours unchanged.'
        );
    }
}
