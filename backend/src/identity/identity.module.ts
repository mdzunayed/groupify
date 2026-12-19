import { Module } from "@nestjs/common";

import { DevelopmentIdentityService } from "./development-identity.service";
import { AuthController } from "./auth.controller";
import { DevelopmentPhoneCodeSender, PHONE_CODE_SENDER } from "./phone-code-sender";

// No SMS provider is approved yet (OD-04): phone codes use the development sender, which sends nothing and accepts
// 222222. A real provider replaces this one binding.
@Module({ controllers: [AuthController],
  providers: [DevelopmentIdentityService, { provide: PHONE_CODE_SENDER, useClass: DevelopmentPhoneCodeSender }],
  exports: [DevelopmentIdentityService] })
export class IdentityModule {}
