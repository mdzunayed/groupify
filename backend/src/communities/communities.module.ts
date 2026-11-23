import { Module } from "@nestjs/common";

import { AccountsModule } from "../accounts/accounts.module";
import { CommunityCreationService } from "./community-creation.service";
import { CommunityAuthorizationService } from "./community-authorization.service";
import { CommunitiesController } from "./communities.controller";
import { CommunityQueryController } from "./community-query.controller";
import { CommunityQueryService } from "./community-query.service";

@Module({
  imports: [AccountsModule],
  controllers: [CommunitiesController, CommunityQueryController],
  providers: [CommunityCreationService, CommunityAuthorizationService, CommunityQueryService],
  exports: [CommunityCreationService, CommunityAuthorizationService, CommunityQueryService],
})
export class CommunitiesModule {}
