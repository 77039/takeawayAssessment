global class PartProductSyncScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        // Run the batch 
        Database.executeBatch(new PartProductSyncBatch(), 200);
    }
}