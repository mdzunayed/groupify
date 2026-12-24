import { Module } from "@nestjs/common";

import { AccountsModule } from "../accounts/accounts.module";
import { RidesModule } from "../rides/rides.module";
import { RealtimeGatewayService } from "./realtime-gateway.service";

@Module({ imports: [AccountsModule, RidesModule], providers: [RealtimeGatewayService] })
export class RealtimeModule {}
