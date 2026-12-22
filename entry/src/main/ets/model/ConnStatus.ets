// Connection status shared by NtfyConnection and the UI.
// Kept in its own module so status mapping does not create import cycles.
export enum ConnStatus {
  DISABLED = 0,
  CONNECTING = 1,
  CONNECTED = 2,
  ERROR_AUTH = 3,
  ERROR_SERVER = 4
}
