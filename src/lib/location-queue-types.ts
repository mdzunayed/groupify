import type { RideLocationSample } from "./rides-api";

export type LocationQueue = Readonly<{
  add(sample: RideLocationSample): Promise<number>;
  first(): Promise<RideLocationSample | null>;
  remove(sampleId: string): Promise<number>;
  clear(): Promise<void>;
  count(): Promise<number>;
}>;
