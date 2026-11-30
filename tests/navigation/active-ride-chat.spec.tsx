import { act, fireEvent, render, screen, userEvent, waitFor } from '@testing-library/react-native';
import Constants from 'expo-constants';
import { randomUUID } from 'expo-crypto';
import { AppState, Platform } from 'react-native';

import { ActiveRideChat } from '../../src/components/ActiveRideChat';
import { openChatQueue } from '../../src/lib/chat-queue';
import type { ChatQueue, PendingChatMessage } from '../../src/lib/chat-queue-types';
import { RidesApiError, type createRidesApi } from '../../src/lib/rides-api';

jest.mock('expo-crypto', () => ({ randomUUID: jest.fn(() => '00000000-0000-4000-8000-000000000009') }));
jest.mock('../../src/lib/chat-queue', () => ({ openChatQueue: jest.fn() }));

const communityId = '00000000-0000-4000-8000-000000000001';
const rideId = '00000000-0000-4000-8000-000000000002';
const message = { id: '00000000-0000-4000-8000-000000000003', sequence: '1',
  senderAccountId: '00000000-0000-4000-8000-000000000004', kind: 'text', viewerRelation: 'sender',
  body: 'Meet at the gate', createdAt: '2026-11-24T10:00:00.000Z' };
const recentMessages = jest.fn();
const messages = jest.fn();
const sendMessage = jest.fn();
const announce = jest.fn();
const acknowledgeMessages = jest.fn();
const messageReceiptSummary = jest.fn();
const api = { recentMessages, messages, sendMessage, announce, acknowledgeMessages, messageReceiptSummary } as unknown as ReturnType<typeof createRidesApi>;
const user = userEvent.setup();
let appState: typeof AppState.currentState;

beforeEach(() => {
  appState = AppState.currentState;
  Object.defineProperty(AppState, 'currentState', { configurable: true, value: 'active' });
  recentMessages.mockReset(); messages.mockReset(); sendMessage.mockReset(); announce.mockReset();
  acknowledgeMessages.mockReset(); messageReceiptSummary.mockReset();
  jest.mocked(openChatQueue).mockReset();
  jest.mocked(randomUUID).mockReset().mockReturnValue('00000000-0000-4000-8000-000000000009');
  recentMessages.mockResolvedValue({ rideId, communityId, messages: [], nextCursor: null });
  messages.mockResolvedValue({ rideId, communityId, messages: [], nextCursor: null });
  sendMessage.mockResolvedValue(message);
  announce.mockResolvedValue({ ...message, kind: 'announcement' });
  acknowledgeMessages.mockResolvedValue(undefined);
  messageReceiptSummary.mockResolvedValue({ messageId: message.id, intendedRecipients: 2, deliveredRecipients: 1, readRecipients: 0 });
});
afterEach(() => { Object.defineProperty(AppState, 'currentState', { configurable: true, value: appState }); });

it('loads only after opening and sends a keyed message with server-only receipt wording', async () => {
  recentMessages.mockResolvedValueOnce({ rideId, communityId, messages: [], nextCursor: null })
    .mockResolvedValueOnce({ rideId, communityId, messages: [message], nextCursor: null });
  await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
  expect(recentMessages).not.toHaveBeenCalled();
  await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
  await waitFor(() => expect(screen.getByRole('button', { name: 'Send ride message' })).toBeEnabled());
  fireEvent.changeText(screen.getByLabelText('Ride message'), message.body);
  await user.press(screen.getByRole('button', { name: 'Send ride message' }));
  await waitFor(() => expect(sendMessage).toHaveBeenCalledTimes(1));
  expect(sendMessage.mock.calls[0].slice(0, 4)).toEqual([communityId, rideId, '00000000-0000-4000-8000-000000000009', message.body]);
  expect(await screen.findByText(message.body)).toBeVisible();
  expect(screen.getByText(/does not prove another rider received or read/i)).toBeVisible();
});

it('retries an unconfirmed send using the same key and text', async () => {
  sendMessage.mockRejectedValueOnce(new RidesApiError('network')).mockResolvedValueOnce(message);
  await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
  await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
  await waitFor(() => expect(screen.getByRole('button', { name: 'Send ride message' })).toBeEnabled());
  fireEvent.changeText(screen.getByLabelText('Ride message'), message.body);
  await user.press(screen.getByRole('button', { name: 'Send ride message' }));
  await waitFor(() => expect(screen.getByRole('button', { name: 'Retry unconfirmed message' })).toBeVisible());
  expect(screen.getByLabelText('Ride message')).toBeDisabled();
  await user.press(screen.getByRole('button', { name: 'Retry unconfirmed message' }));
  await waitFor(() => expect(sendMessage).toHaveBeenCalledTimes(2));
  expect(sendMessage.mock.calls[0].slice(0, 4)).toEqual(sendMessage.mock.calls[1].slice(0, 4));
});

it('clears the visible conversation when the app backgrounds', async () => {
  recentMessages.mockResolvedValue({ rideId, communityId, messages: [message], nextCursor: null });
  let change: ((state: 'active' | 'background') => void) | undefined;
  const listener = jest.spyOn(AppState, 'addEventListener').mockImplementation((_event, callback) => {
    change = callback as typeof change; return { remove: jest.fn() };
  });
  try {
    await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
    await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
    expect(await screen.findByText(message.body)).toBeVisible();
    await act(async () => change?.('background'));
    expect(screen.queryByText(message.body)).toBeNull();
    expect(screen.getByRole('button', { name: 'Open ride chat' })).toBeVisible();
  } finally { listener.mockRestore(); }
});

it('offers the distinct announcement action only to a current Leader view', async () => {
  recentMessages.mockResolvedValueOnce({ rideId, communityId, messages: [], nextCursor: null })
    .mockResolvedValueOnce({ rideId, communityId, messages: [{ ...message, kind: 'announcement' }], nextCursor: null });
  await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Leader" />);
  await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
  await waitFor(() => expect(screen.getByRole('button', { name: 'Post Leader announcement' })).toBeEnabled());
  fireEvent.changeText(screen.getByLabelText('Ride message'), message.body);
  await user.press(screen.getByRole('button', { name: 'Post Leader announcement' }));
  await waitFor(() => expect(announce).toHaveBeenCalledTimes(1));
  expect(sendMessage).not.toHaveBeenCalled();
  expect(await screen.findByText(/^Leader announcement ·/)).toBeVisible();
});

it('acknowledges client delivery after loading and read only after the rider action', async () => {
  recentMessages.mockResolvedValue({ rideId, communityId,
    messages: [{ ...message, viewerRelation: 'recipient' }], nextCursor: null });
  await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
  await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
  expect(await screen.findByText(message.body)).toBeVisible();
  await waitFor(() => expect(acknowledgeMessages).toHaveBeenCalledWith(communityId, rideId, [message.id], 'delivered', expect.anything()));
  expect(acknowledgeMessages).toHaveBeenCalledTimes(1);
  await user.press(screen.getByRole('button', { name: 'Mark displayed messages as read' }));
  await waitFor(() => expect(acknowledgeMessages).toHaveBeenCalledWith(communityId, rideId, [message.id], 'read', expect.anything()));
  expect(await screen.findByText(/Read acknowledgement saved/)).toBeVisible();
});

it('shows only sender-requested aggregate status without claiming a human read the text', async () => {
  recentMessages.mockResolvedValue({ rideId, communityId, messages: [message], nextCursor: null });
  await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
  await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
  expect(await screen.findByText(message.body)).toBeVisible();
  expect(acknowledgeMessages).not.toHaveBeenCalled();
  await user.press(screen.getByRole('button', { name: 'Check message 1 delivery status' }));
  await waitFor(() => expect(messageReceiptSummary).toHaveBeenCalledWith(communityId, rideId, message.id, expect.anything()));
  expect(await screen.findByText(/1 of 2 recipients acknowledged delivery/)).toBeVisible();
});

it('saves the exact intent before an Android send and restores it after a component restart', async () => {
  const platform = Object.getOwnPropertyDescriptor(Platform, 'OS');
  const ownership = Object.getOwnPropertyDescriptor(Constants, 'appOwnership');
  Object.defineProperty(Platform, 'OS', { configurable: true, value: 'android' });
  Object.defineProperty(Constants, 'appOwnership', { configurable: true, value: null });
  let saved: PendingChatMessage | null = null;
  const queue = { add: jest.fn(async (item: PendingChatMessage) => { saved = item; return 1; }),
    first: jest.fn(async () => saved), remove: jest.fn(async () => { saved = null; return 0; }),
    clear: jest.fn(), count: jest.fn() } as unknown as ChatQueue;
  jest.mocked(openChatQueue).mockResolvedValue(queue);
  sendMessage.mockRejectedValueOnce(new RidesApiError('network')).mockResolvedValueOnce(message);
  try {
    const first = await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
    await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
    await waitFor(() => expect(screen.getByRole('button', { name: 'Send ride message' })).toBeEnabled());
    fireEvent.changeText(screen.getByLabelText('Ride message'), message.body);
    await user.press(screen.getByRole('button', { name: 'Send ride message' }));
    await waitFor(() => expect(screen.getByRole('button', { name: 'Retry unconfirmed message' })).toBeVisible());
    expect(queue.add).toHaveBeenCalledTimes(1);
    expect(jest.mocked(queue.add).mock.invocationCallOrder[0]).toBeLessThan(sendMessage.mock.invocationCallOrder[0]);
    expect(saved).toMatchObject({ requestKey: '00000000-0000-4000-8000-000000000009', kind: 'text', text: message.body });
    await act(async () => { first.unmount(); });
    await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
    await waitFor(() => expect(screen.getByRole('button', { name: 'Open ride chat' })).toBeEnabled());
    await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
    await waitFor(() => expect(queue.remove).toHaveBeenCalledWith('00000000-0000-4000-8000-000000000009'));
    expect(queue.add).toHaveBeenCalledTimes(1);
    expect(sendMessage.mock.calls[0].slice(0, 4)).toEqual(sendMessage.mock.calls[1].slice(0, 4));
    expect(saved).toBeNull();
  } finally {
    if (platform) Object.defineProperty(Platform, 'OS', platform);
    if (ownership) Object.defineProperty(Constants, 'appOwnership', ownership);
    jest.mocked(openChatQueue).mockReset();
  }
});

it('blocks Android sends when encrypted storage cannot open', async () => {
  const platform = Object.getOwnPropertyDescriptor(Platform, 'OS');
  const ownership = Object.getOwnPropertyDescriptor(Constants, 'appOwnership');
  Object.defineProperty(Platform, 'OS', { configurable: true, value: 'android' });
  Object.defineProperty(Constants, 'appOwnership', { configurable: true, value: null });
  jest.mocked(openChatQueue).mockRejectedValue(new Error('SQLCipher unavailable'));
  try {
    await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
    await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
    expect(await screen.findByText(/This Android build cannot safely save pending chat drafts/)).toBeVisible();
    expect(screen.getByRole('button', { name: 'Send ride message' })).toBeDisabled();
    expect(sendMessage).not.toHaveBeenCalled();
  } finally {
    if (platform) Object.defineProperty(Platform, 'OS', platform);
    if (ownership) Object.defineProperty(Constants, 'appOwnership', ownership);
  }
});

it('keeps later offline drafts behind the oldest encrypted request key', async () => {
  const platform = Object.getOwnPropertyDescriptor(Platform, 'OS');
  const ownership = Object.getOwnPropertyDescriptor(Constants, 'appOwnership');
  Object.defineProperty(Platform, 'OS', { configurable: true, value: 'android' });
  Object.defineProperty(Constants, 'appOwnership', { configurable: true, value: null });
  const firstKey = '00000000-0000-4000-8000-000000000010';
  const secondKey = '00000000-0000-4000-8000-000000000011';
  jest.mocked(randomUUID).mockReturnValueOnce(firstKey).mockReturnValueOnce(secondKey);
  const rows: PendingChatMessage[] = [];
  const queue = { add: jest.fn(async (item: PendingChatMessage) => { rows.push(item); return rows.length; }),
    first: jest.fn(async () => rows[0] ?? null),
    remove: jest.fn(async (key: string) => { const index = rows.findIndex((item) => item.requestKey === key);
      if (index >= 0) rows.splice(index, 1); return rows.length; }),
    clear: jest.fn(), count: jest.fn(async () => rows.length) } as unknown as ChatQueue;
  jest.mocked(openChatQueue).mockResolvedValue(queue);
  sendMessage.mockRejectedValueOnce(new RidesApiError('network')).mockResolvedValue(message);
  try {
    await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
    await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
    await waitFor(() => expect(screen.getByRole('button', { name: 'Send ride message' })).toBeEnabled());
    fireEvent.changeText(screen.getByLabelText('Ride message'), 'First offline message');
    await user.press(screen.getByRole('button', { name: 'Send ride message' }));
    await waitFor(() => expect(screen.getByRole('button', { name: 'Retry unconfirmed message' })).toBeEnabled());
    fireEvent.changeText(screen.getByLabelText('Ride message'), 'Second offline message');
    await user.press(screen.getByRole('button', { name: 'Send ride message' }));
    await waitFor(() => expect(screen.getByText(/2 encrypted pending messages/)).toBeVisible());
    expect(rows.map((item) => item.requestKey)).toEqual([firstKey, secondKey]);
    expect(sendMessage).toHaveBeenCalledTimes(1);
    fireEvent.changeText(screen.getByLabelText('Ride message'), 'Unsent editor text');
    await user.press(screen.getByRole('button', { name: 'Retry unconfirmed message' }));
    await waitFor(() => expect(queue.remove).toHaveBeenCalledWith(firstKey));
    await waitFor(() => expect(queue.remove).toHaveBeenCalledWith(secondKey));
    expect(rows).toHaveLength(0);
    expect(screen.getByLabelText('Ride message').props.value).toBe('Unsent editor text');
    expect(sendMessage.mock.calls.map((call) => call[2])).toEqual([firstKey, firstKey, secondKey]);
  } finally {
    if (platform) Object.defineProperty(Platform, 'OS', platform);
    if (ownership) Object.defineProperty(Constants, 'appOwnership', ownership);
  }
});

it('stops automatic replay after a current-access rejection while retaining the encrypted draft', async () => {
  const platform = Object.getOwnPropertyDescriptor(Platform, 'OS');
  const ownership = Object.getOwnPropertyDescriptor(Constants, 'appOwnership');
  Object.defineProperty(Platform, 'OS', { configurable: true, value: 'android' });
  Object.defineProperty(Constants, 'appOwnership', { configurable: true, value: null });
  const queued = { requestKey: '00000000-0000-4000-8000-000000000012', kind: 'text' as const,
    text: 'Do not send without access', createdAt: '2026-11-24T10:00:00.000Z' };
  const queue = { first: jest.fn(async () => queued), count: jest.fn(async () => 1), add: jest.fn(),
    remove: jest.fn(), clear: jest.fn() } as unknown as ChatQueue;
  jest.mocked(openChatQueue).mockResolvedValue(queue);
  sendMessage.mockRejectedValue(new RidesApiError('forbidden'));
  try {
    await render(<ActiveRideChat api={api} identityKey="rider-fixture" communityId={communityId} rideId={rideId} role="Member" />);
    await user.press(screen.getByRole('button', { name: 'Open ride chat' }));
    await waitFor(() => expect(sendMessage).toHaveBeenCalledTimes(1));
    expect(await screen.findByText(/Message was rejected/)).toBeVisible();
    jest.useFakeTimers();
    await act(async () => { await jest.advanceTimersByTimeAsync(30000); });
    expect(sendMessage).toHaveBeenCalledTimes(1);
    expect(queue.remove).not.toHaveBeenCalled();
  } finally {
    jest.useRealTimers();
    if (platform) Object.defineProperty(Platform, 'OS', platform);
    if (ownership) Object.defineProperty(Constants, 'appOwnership', ownership);
  }
});
