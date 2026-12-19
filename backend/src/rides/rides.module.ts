import { Module } from "@nestjs/common";

import { AccountsModule } from "../accounts/accounts.module";
import { CommunitiesModule } from "../communities/communities.module";
import { RideCreationService } from "./ride-creation.service";
import { RideLifecycleService } from "./ride-lifecycle.service";
import { RideRouteService } from "./ride-route.service";
import { RidesController } from "./rides.controller";
import { RideRoutesController } from "./ride-routes.controller";
import { RideQueryService } from "./ride-query.service";
import { RideParticipationService } from "./ride-participation.service";
import { RideWorkflowsController } from "./ride-workflows.controller";
import { RideEventsService } from "./ride-events.service";
import { RideEventsController } from "./ride-events.controller";
import { ActiveRideAuthorizationService } from "./active-ride-authorization.service";
import { RideEmergencyLedgerService } from "./ride-emergency-ledger.service";
import { RideEmergencyStatusController } from "./ride-emergency-status.controller";
import { SavedRoutesController } from "./saved-routes.controller";
import { SavedRoutesService } from "./saved-routes.service";
import { MyRidesController } from "./my-rides.controller";
import { MyRidesService } from "./my-rides.service";
import { MyActivityController } from "./my-activity.controller";
import { MyActivityService } from "./my-activity.service";

@Module({
  imports: [AccountsModule, CommunitiesModule],
  controllers: [RidesController, RideRoutesController, RideWorkflowsController, RideEventsController, RideEmergencyStatusController, SavedRoutesController, MyRidesController, MyActivityController],
  providers: [RideCreationService, RideLifecycleService, RideRouteService, RideQueryService, RideParticipationService, RideEventsService, ActiveRideAuthorizationService, RideEmergencyLedgerService, SavedRoutesService, MyRidesService, MyActivityService],
  exports: [RideCreationService, RideLifecycleService, RideRouteService, RideQueryService, RideParticipationService, RideEventsService, ActiveRideAuthorizationService, RideEmergencyLedgerService],
})
export class RidesModule {}
