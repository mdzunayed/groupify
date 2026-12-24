// Agora's token builder ships without types for its AccessToken2 module. Only the parts Groupify uses are declared.
declare module "agora-token/src/AccessToken2" {
  export class ServiceRtc {
    constructor(channelName: string, uid: number);
    add_privilege(privilege: number, expire: number): void;
    static kPrivilegeJoinChannel: number;
    static kPrivilegePublishAudioStream: number;
  }
  export class AccessToken2 {
    constructor(appId: string, appCertificate: string, issueTs: number, expire: number);
    add_service(service: ServiceRtc): void;
    build(): string;
    from_string(token: string): boolean;
    services: { __privileges: Record<number, number>; __channel_name: string; __uid: string }[];
    issueTs: number;
    expire: number;
  }
}
