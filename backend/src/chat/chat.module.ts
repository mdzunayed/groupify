import { Module } from "@nestjs/common";

import { RidesModule } from "../rides/rides.module";
import { RideChatController } from "./ride-chat.controller";
import { RideChatService } from "./ride-chat.service";

@Module({ imports: [RidesModule], controllers: [RideChatController], providers: [RideChatService], exports: [RideChatService] })
export class ChatModule {}
