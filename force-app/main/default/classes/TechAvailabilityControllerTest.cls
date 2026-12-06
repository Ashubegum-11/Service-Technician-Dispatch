@IsTest(SeeAllData=false)
private class TechAvailabilityControllerTest {
    private static String activeAvailabilityValue() {
        for (Schema.PicklistEntry entry :
            Schema.SObjectType.Technician__c.fields.Availability_Status__c.getPicklistValues()
        ) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        System.assert(false, 'Expected an active Technician availability value.');
        return null;
    }

    private static Technician__c createTechnician(String name, String email, String availability) {
        return new Technician__c(
            Name = name,
            Email__c = email,
            Phone_Number__c = '8005550100',
            Experience_Years__c = 5,
            Service_Area__c = 'Test Zone',
            Availability_Status__c = availability,
            Joining_Date__c = Date.today()
        );
    }

    @IsTest
    static void returnsTechniciansInNameOrder() {
        String availability = activeAvailabilityValue();
        insert new List<Technician__c>{
            createTechnician('Z Dashboard Technician', 'z.dashboard@example.test', availability),
            createTechnician('A Dashboard Technician', 'a.dashboard@example.test', availability)
        };

        Test.startTest();
        List<TechnicianAvailabilityRow> technicians =
            TechAvailabilityController.getTechnicians();
        Test.stopTest();

        System.assertEquals(2, technicians.size(), 'Both test technicians should be returned.');
        System.assertEquals('A Dashboard Technician', technicians[0].Name);
        System.assertEquals('a.dashboard@example.test', technicians[0].email);
        System.assertEquals('8005550100', technicians[0].phoneNumber);
        System.assertEquals(5, technicians[0].experienceYears);
        System.assertEquals(availability, technicians[0].availabilityStatus);
        System.assertEquals('Z Dashboard Technician', technicians[1].Name);
    }

    @IsTest
    static void dispatcherCanReadButCannotEditTechnicians() {
        String token = String.valueOf(DateTime.now().getTime());
        Profile dispatcherProfile = [
            SELECT Id FROM Profile WHERE Name = 'Standard Platform User' LIMIT 1
        ];
        User dispatcher = new User(
            Alias = 'techview',
            Email = 'tech.view.' + token + '@example.test',
            EmailEncodingKey = 'UTF-8',
            IsActive = true,
            LastName = 'Technician Viewer',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = dispatcherProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'tech.view.' + token + '@example.test'
        );
        insert dispatcher;
        PermissionSet accessSet = [
            SELECT Id FROM PermissionSet WHERE Name = 'Service_Technician_Access' LIMIT 1
        ];
        insert new PermissionSetAssignment(AssigneeId = dispatcher.Id, PermissionSetId = accessSet.Id);

        String availability = activeAvailabilityValue();
        System.runAs(dispatcher) {
            List<Technician__c> fixtures = new List<Technician__c>{
                createTechnician('Z Dispatcher Technician', 'z.dispatcher@example.test', availability),
                createTechnician('A Dispatcher Technician', 'a.dispatcher@example.test', availability)
            };
            Database.insert(fixtures, AccessLevel.SYSTEM_MODE);

            System.assert(Schema.SObjectType.Technician__c.isAccessible());
            System.assertEquals(false, Schema.SObjectType.Technician__c.isUpdateable(),
                'Dispatcher must not be able to edit existing Technician records.');

            Test.startTest();
            List<TechnicianAvailabilityRow> technicians = TechAvailabilityController.getTechnicians();
            Test.stopTest();

            System.assertEquals(2, technicians.size());
            System.assertEquals('A Dispatcher Technician', technicians[0].Name);
            System.assertEquals('a.dispatcher@example.test', technicians[0].email);
            System.assertEquals('8005550100', technicians[0].phoneNumber);
            System.assertEquals(5, technicians[0].experienceYears);
            System.assertEquals(availability, technicians[0].availabilityStatus);

            Database.SaveResult editAttempt = Database.update(
                new Technician__c(Id = technicians[0].Id, Name = 'Edited by dispatcher'),
                false,
                AccessLevel.USER_MODE
            );
            System.assertEquals(false, editAttempt.isSuccess(),
                'A dispatcher must not be able to update an existing Technician record.');
            System.assert(!editAttempt.getErrors().isEmpty(),
                'The rejected update should report a permission error.');
        }
    }
}