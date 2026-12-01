import { Module } from "@nestjs/common";

import { DevelopmentIdentityService } from "./development-identity.service";
import { AuthController } from "./auth.controller";

@Module({ controllers: [AuthController], providers: [DevelopmentIdentityService], exports: [DevelopmentIdentityService] })
export class IdentityModule {}
