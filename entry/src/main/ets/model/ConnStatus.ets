// Connection status shared by NtfyConnection, KeepAlive and the UI.
// Kept in its own module so KeepAlive can map statuses to notification
// texts without importing NtfyConnection (which imports KeepAlive).
export enum ConnStatus {
  DISABLED = 0,
  CONNECTING = 1,
  CONNECTED = 2,
  RECONNECTING = 3,
  ERROR_AUTH = 4,
  ERROR_SERVER = 5
}