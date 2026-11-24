import { Module } from "@nestjs/common";

import { RidesModule } from "../rides/rides.module";
import { SpeakerSlotService } from "./speaker-slot.service";

@Module({ imports: [RidesModule], providers: [SpeakerSlotService], exports: [SpeakerSlotService] })
export class PttModule {}
