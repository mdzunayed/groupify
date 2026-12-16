import { Module } from "@nestjs/common";

import { RidesModule } from "../rides/rides.module";
import { RideSpeakerController } from "./ride-speaker.controller";
import { SpeakerSlotService } from "./speaker-slot.service";

@Module({ imports: [RidesModule], controllers: [RideSpeakerController], providers: [SpeakerSlotService], exports: [SpeakerSlotService] })
export class PttModule {}
