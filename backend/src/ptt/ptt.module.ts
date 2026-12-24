import { Module } from "@nestjs/common";

import { ActiveRideAuthorizationService } from "../rides/active-ride-authorization.service";
import { RidesModule } from "../rides/rides.module";
import { RideSpeakerController } from "./ride-speaker.controller";
import { RideVoiceController } from "./ride-voice.controller";
import { SpeakerSlotService } from "./speaker-slot.service";
import { VoiceTokenService } from "./voice-token.service";

@Module({
  imports: [RidesModule],
  controllers: [RideSpeakerController, RideVoiceController],
  providers: [SpeakerSlotService,
    { provide: VoiceTokenService, useFactory: (rides: ActiveRideAuthorizationService) => new VoiceTokenService(rides), inject: [ActiveRideAuthorizationService] }],
  exports: [SpeakerSlotService, VoiceTokenService],
})
export class PttModule {}
