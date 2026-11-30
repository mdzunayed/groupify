import { Module } from "@nestjs/common";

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

@Module({
  imports: [CommunitiesModule],
  controllers: [RidesController, RideRoutesController, RideWorkflowsController, RideEventsController, RideEmergencyStatusController],
  providers: [RideCreationService, RideLifecycleService, RideRouteService, RideQueryService, RideParticipationService, RideEventsService, ActiveRideAuthorizationService, RideEmergencyLedgerService],
  exports: [RideCreationService, RideLifecycleService, RideRouteService, RideQueryService, RideParticipationService, RideEventsService, ActiveRideAuthorizationService, RideEmergencyLedgerService],
})
export class RidesModule {}
