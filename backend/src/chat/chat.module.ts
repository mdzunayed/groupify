import { Module } from "@nestjs/common";

import { RidesModule } from "../rides/rides.module";
import { RideChatService } from "./ride-chat.service";

@Module({ imports: [RidesModule], providers: [RideChatService], exports: [RideChatService] })
export class ChatModule {}
