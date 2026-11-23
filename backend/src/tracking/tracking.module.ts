import { Module } from "@nestjs/common";

import { CommunitiesModule } from "../communities/communities.module";
import { RidesModule } from "../rides/rides.module";
import { LocationConsentController } from "./location-consent.controller";
import { LocationConsentService } from "./location-consent.service";
import { LocationSampleController } from "./location-sample.controller";
import { LocationSampleService } from "./location-sample.service";
import { LiveLocationController } from "./live-location.controller";
import { LiveLocationService } from "./live-location.service";

@Module({
  imports: [CommunitiesModule, RidesModule],
  controllers: [LocationConsentController, LocationSampleController, LiveLocationController],
  providers: [LocationConsentService, LocationSampleService, LiveLocationService],
  exports: [LocationConsentService, LocationSampleService, LiveLocationService],
})
export class TrackingModule {}
