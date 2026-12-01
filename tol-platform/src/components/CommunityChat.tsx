import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { MessageCircle, Send, X } from 'lucide-react'
import { supabase } from '../lib/supabase'
import './CommunityChat.css'

type CommunityMessage = {
  id: string
  sender_id: string
  sender_name: string
  body: string
  created_at: string
}

type CommunityChatProps = {
  groupId: string
  groupName: string
  onClose: () => void
}

const formatTime = (value: string) =>
  new Date(value).toLocaleString('en-NG', { dateStyle: 'medium', timeStyle: 'short' })

export default function CommunityChat({ groupId, groupName, onClose }: CommunityChatProps) {
  const [userId, setUserId] = useState('')
  const [messages, setMessages] = useState<CommunityMessage[]>([])
  const [draft, setDraft] = useState('')
  const [loading, setLoading] = useState(true)
  const [sending, setSending] = useState(false)
  const [error, setError] = useState('')
  const messagesEndRef = useRef<HTMLDivElement>(null)

  const loadMessages = useCallback(async () => {
    if (!supabase) return
    const { data, error: loadError } = await supabase.rpc('list_community_chat_messages', {
      target_group_id: groupId,
      result_limit: 100,
    })
    if (loadError) {
      setError(loadError.message)
      return
    }
    setMessages((data ?? []) as CommunityMessage[])
    setError('')
  }, [groupId])

  useEffect(() => {
    if (!supabase) return
    let active = true
    const client = supabase
    let channel: ReturnType<typeof client.channel> | null = null

    const initialize = async () => {
      const { data, error: authError } = await client.auth.getUser()
      if (!active) return
      if (authError) {
        setError(authError.message)
        setLoading(false)
        return
      }
      if (!data.user) {
        setError('Sign in to view this community chat.')
        setLoading(false)
        return
      }

      setUserId(data.user.id)
      channel = client
        .channel(`community-chat:${groupId}:${data.user.id}`)
        .on('postgres_changes', {
          event: 'INSERT',
          schema: 'public',
          table: 'community_chat_messages',
          filter: `group_id=eq.${groupId}`,
        }, () => { void loadMessages() })
        .subscribe((status) => {
          if (!active) return
          if (status === 'SUBSCRIBED') void loadMessages()
          if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
            setError('Live updates are unavailable. Try closing and reopening this chat.')
          }
        })

      await loadMessages()
      if (active) setLoading(false)
    }

    void initialize().catch((loadError: unknown) => {
      if (!active) return
      setError(loadError instanceof Error ? loadError.message : 'Could not open this community chat.')
      setLoading(false)
    })

    return () => {
      active = false
      if (channel) void client.removeChannel(channel)
    }
  }, [groupId, loadMessages])

  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ block: 'end' })
  }, [messages])

  const sendMessage = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const body = draft.trim()
    if (!supabase || !body || sending) return
    setSending(true)
    setError('')
    try {
      const { error: sendError } = await supabase.rpc('send_community_chat_message', {
        target_group_id: groupId,
        message_body: body,
      })
      if (sendError) {
        setError(sendError.message)
        return
      }
      setDraft('')
      await loadMessages()
    } catch (sendError) {
      setError(sendError instanceof Error ? sendError.message : 'Could not send your message.')
    } finally {
      setSending(false)
    }
  }

  return (
    <section className="community-chat" aria-label={`${groupName} chat`}>
      <header className="community-chat-header">
        <div>
          <h3><MessageCircle size={17} aria-hidden="true" /> {groupName} chat</h3>
          <p>Messages are visible to community members.</p>
        </div>
        <button
          className="community-chat-close"
          type="button"
          aria-label={`Close ${groupName} chat`}
          onClick={onClose}
        >
          <X size={18} aria-hidden="true" />
        </button>
      </header>

      {error && <p className="alert alert-error community-chat-error" role="alert">{error}</p>}

      <div className="community-chat-messages" role="log" aria-live="polite" aria-relevant="additions text">
        {loading && <p className="muted" role="status">Loading chat…</p>}
        {!loading && messages.length === 0 && (
          <p className="muted community-chat-empty">No messages yet. Start the conversation.</p>
        )}
        {messages.map((message) => (
          <article
            className={`community-chat-message${message.sender_id === userId ? ' is-own-message' : ''}`}
            key={message.id}
          >
            <div className="community-chat-message-meta">
              <strong>{message.sender_id === userId ? 'You' : message.sender_name}</strong>
              <time dateTime={message.created_at}>{formatTime(message.created_at)}</time>
            </div>
            <p>{message.body}</p>
          </article>
        ))}
        <div ref={messagesEndRef} />
      </div>

      <form className="community-chat-composer" onSubmit={(event) => void sendMessage(event)}>
        <label className="visually-hidden" htmlFor={`community-chat-${groupId}`}>Message {groupName}</label>
        <input
          id={`community-chat-${groupId}`}
          value={draft}
          onChange={(event) => setDraft(event.target.value)}
          placeholder={`Message ${groupName}…`}
          maxLength={2000}
          disabled={loading || !userId}
          required
        />
        <button className="btn btn-primary" type="submit" disabled={sending || loading || !draft.trim()}>
          <Send size={16} aria-hidden="true" />
          {sending ? 'Sending…' : 'Send'}
        </button>
      </form>
    </section>
  )
}
