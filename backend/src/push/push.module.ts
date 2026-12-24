import { Module } from "@nestjs/common";

import { AccountsModule } from "../accounts/accounts.module";
import { PushDevicesController } from "./push-devices.controller";
import { PushDevicesService } from "./push-devices.service";

@Module({ imports: [AccountsModule], controllers: [PushDevicesController], providers: [PushDevicesService] })
export class PushModule {}
