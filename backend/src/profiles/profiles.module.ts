import { Module } from "@nestjs/common";

import { AccountsModule } from "../accounts/accounts.module";
import { IdentityModule } from "../identity/identity.module";
import { ProfilesController } from "./profiles.controller";
import { ProfileTextService } from "./profile-text.service";
import { ProfilePhotoService } from "./profile-photo.service";

@Module({ imports: [AccountsModule, IdentityModule], controllers: [ProfilesController], providers: [ProfileTextService, ProfilePhotoService] })
export class ProfilesModule {}
