import { Module } from "@nestjs/common";

import { AccountsModule } from "./accounts/accounts.module";
import { ChatModule } from "./chat/chat.module";
import { CommunitiesModule } from "./communities/communities.module";
import { HealthModule } from "./health.module";
import { HttpInfrastructureModule } from "./http/http.module";
import { IdentityModule } from "./identity/identity.module";
import { RealtimeModule } from "./realtime/realtime.module";
import { RideSignalsModule } from "./realtime/ride-signals.service";
import { ProfilesModule } from "./profiles/profiles.module";
import { PttModule } from "./ptt/ptt.module";
import { RidesModule } from "./rides/rides.module";
import { TrackingModule } from "./tracking/tracking.module";

@Module({ imports: [HttpInfrastructureModule, RideSignalsModule, HealthModule, IdentityModule, AccountsModule, CommunitiesModule, RealtimeModule, ProfilesModule, RidesModule, TrackingModule, PttModule, ChatModule] })
export class AppModule {}
