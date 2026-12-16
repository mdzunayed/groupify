import { Module } from "@nestjs/common";

import { AccountsModule } from "../accounts/accounts.module";
import { CommunityCreationService } from "./community-creation.service";
import { CommunityDescriptionService } from "./community-description.service";
import { CommunityAuthorizationService } from "./community-authorization.service";
import { CommunitiesController } from "./communities.controller";
import { CommunityMembersController } from "./community-members.controller";
import { CommunityMembersService } from "./community-members.service";
import { CommunityQueryController } from "./community-query.controller";
import { CommunityQueryService } from "./community-query.service";

@Module({
  imports: [AccountsModule],
  controllers: [CommunitiesController, CommunityQueryController, CommunityMembersController],
  providers: [CommunityCreationService, CommunityDescriptionService, CommunityAuthorizationService, CommunityQueryService, CommunityMembersService],
  exports: [CommunityCreationService, CommunityAuthorizationService, CommunityQueryService],
})
export class CommunitiesModule {}
