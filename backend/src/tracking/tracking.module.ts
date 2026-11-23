import { Module } from "@nestjs/common";

import { CommunitiesModule } from "../communities/communities.module";
import { RidesModule } from "../rides/rides.module";
import { LocationConsentController } from "./location-consent.controller";
import { LocationConsentService } from "./location-consent.service";

@Module({
  imports: [CommunitiesModule, RidesModule],
  controllers: [LocationConsentController],
  providers: [LocationConsentService],
  exports: [LocationConsentService],
})
export class TrackingModule {}
