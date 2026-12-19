import { Module } from "@nestjs/common";

import { AccountsModule } from "../accounts/accounts.module";
import { CommunityAnnouncementsController } from "./community-announcements.controller";
import { CommunityAnnouncementsService } from "./community-announcements.service";
import { CommunityCreationService } from "./community-creation.service";
import { CommunityDescriptionService } from "./community-description.service";
import { CommunityDiscoverController, CommunityMembershipController } from "./community-discovery.controller";
import { CommunityDiscoveryService } from "./community-discovery.service";
import { CommunityAuthorizationService } from "./community-authorization.service";
import { CommunityInvitationController, CommunityMembershipChangesController } from "./community-membership-changes.controller";
import { CommunityMembershipChangesService } from "./community-membership-changes.service";
import { CommunitiesController } from "./communities.controller";
import { CommunityMembersController } from "./community-members.controller";
import { CommunityMembersService } from "./community-members.service";
import { CommunityQueryController } from "./community-query.controller";
import { CommunityQueryService } from "./community-query.service";

@Module({
  imports: [AccountsModule],
  controllers: [CommunitiesController, CommunityQueryController, CommunityMembersController, CommunityAnnouncementsController,
    CommunityDiscoverController, CommunityMembershipController, CommunityMembershipChangesController, CommunityInvitationController],
  providers: [CommunityCreationService, CommunityDescriptionService, CommunityAuthorizationService, CommunityQueryService, CommunityMembersService, CommunityAnnouncementsService,
    CommunityDiscoveryService, CommunityMembershipChangesService],
  exports: [CommunityCreationService, CommunityAuthorizationService, CommunityQueryService],
})
export class CommunitiesModule {}
