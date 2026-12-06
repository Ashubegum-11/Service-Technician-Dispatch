@IsTest(SeeAllData=false)
private class WorkOrderDataModelTest {
    @IsTest
    static void approvedExpenseRollupAndCustomerFormula() {
        Customer__c customer = new Customer__c(
            Name = 'Rollup Test Customer',
            Customer_Email__c = 'rollup.test@example.test',
            Phone_Number__c = '8005550199',
            Street_Address__c = '1 Test Way',
            City__c = 'Test City',
            State__c = 'CA',
            Postal_Code__c = '90000',
            Customer_Type__c = 'Residential'
        );
        insert customer;

        Service_Request__c requestRecord = new Service_Request__c(
            Customer__c = customer.Id,
            Request_Status__c = 'New',
            Priority__c = 'Medium',
            Service_Category__c = 'AC Repair'
        );
        insert requestRecord;

        Work_Order__c workOrder = new Work_Order__c(
            Name = 'Rollup Test Work Order',
            Service_Request__c = requestRecord.Id
        );
        insert workOrder;

        insert new List<Service_Expense__c>{
            new Service_Expense__c(
                Name = 'Approved Test Expense',
                Work_Order__c = workOrder.Id,
                Expense_Date__c = Date.today(),
                Expense_Type__c = 'Travel',
                Approval_Status__c = 'Approved',
                Amount__c = 12.50
            ),
            new Service_Expense__c(
                Name = 'Pending Test Expense',
                Work_Order__c = workOrder.Id,
                Expense_Date__c = Date.today(),
                Expense_Type__c = 'Travel',
                Approval_Status__c = 'Pending',
                Amount__c = 7.50
            )
        };

        Work_Order__c result = [
            SELECT Approved_Service_Expenses__c,
                   Total_Service_Expenses__c,
                   Service_Customer_Name__c
            FROM Work_Order__c
            WHERE Id = :workOrder.Id
        ];

        System.assertEquals(12.50, result.Approved_Service_Expenses__c,
            'The filtered roll-up should include only approved expenses.');
        System.assertEquals(20.00, result.Total_Service_Expenses__c,
            'The existing unfiltered roll-up should remain unchanged.');
        System.assertEquals(customer.Name, result.Service_Customer_Name__c,
            'The cross-object formula should show the request customer name.');
    }
}