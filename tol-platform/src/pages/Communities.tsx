import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { MessageCircle, Search, Tag, UsersRound } from 'lucide-react'
import CommunityChat from '../components/CommunityChat'
import { supabase } from '../lib/supabase'
import { recordAccountActivity } from '../lib/activity'
import './Communities.css'

type CommunityGroup = {
  group_id: string
  group_type: 'general' | 'niche'
  group_value: string
  member_count: number
  is_member: boolean
}

type PageStatus = 'loading' | 'ready' | 'signed-out' | 'unconfigured' | 'error'
type GroupFilter = 'all' | 'general' | 'niche' | 'joined'

export default function Communities() {
  const [status, setStatus] = useState<PageStatus>(supabase ? 'loading' : 'unconfigured')
  const [groups, setGroups] = useState<CommunityGroup[]>([])
  const [loading, setLoading] = useState(true)
  const [search, setSearch] = useState('')
  const [filter, setFilter] = useState<GroupFilter>('all')
  const [busyGroupId, setBusyGroupId] = useState('')
  const [openChatId, setOpenChatId] = useState('')
  const [error, setError] = useState('')

  useEffect(() => {
    if (!supabase) return
    let active = true
    const client = supabase

    const loadGroups = async () => {
      try {
        const { data: userData, error: authError } = await client.auth.getUser()
        if (!active) return
        if (authError) {
          setError(authError.message)
          setStatus('error')
          setLoading(false)
          return
        }
        if (!userData.user) {
          setStatus('signed-out')
          setLoading(false)
          return
        }

        const { data, error: groupError } = await client.rpc('get_builtin_groups', {
          search_text: '',
          group_type_filter: null,
        })
        if (!active) return
        if (groupError) {
          setError(groupError.message)
          setStatus('error')
          setLoading(false)
          return
        }

        setGroups((data ?? []) as CommunityGroup[])
        setStatus('ready')
        setLoading(false)
      } catch (loadError) {
        if (!active) return
        setError(loadError instanceof Error ? loadError.message : 'Could not load communities.')
        setStatus('error')
        setLoading(false)
      }
    }

    void loadGroups()
    return () => { active = false }
  }, [])

  const visibleGroups = useMemo(() => {
    const term = search.trim().toLowerCase()
    return groups.filter((group) => {
      const matchesText = !term || group.group_value.toLowerCase().includes(term)
      const matchesFilter = filter === 'all'
        || (filter === 'joined' && group.is_member)
        || group.group_type === filter
      return matchesText && matchesFilter
    })
  }, [filter, groups, search])
  const hasNicheMembership = groups.some((group) => group.group_type === 'niche' && group.is_member)

  const toggleMembership = async (group: CommunityGroup) => {
    if (!supabase || busyGroupId) return
    const client = supabase
    setError('')
    setBusyGroupId(group.group_id)
    try {
      const { error: membershipError } = await client.rpc(
        group.is_member ? 'leave_builtin_group' : 'join_builtin_group',
        { target_group_id: group.group_id },
      )
      if (membershipError) {
        setError(membershipError.message)
        return
      }
      setGroups((current) => current.map((item) => item.group_id === group.group_id
        ? {
            ...item,
            is_member: !item.is_member,
            member_count: Math.max(0, item.member_count + (item.is_member ? -1 : 1)),
          }
        : item,
      ))
      if (group.is_member && openChatId === group.group_id) setOpenChatId('')
      const activityError = await recordAccountActivity(
        group.is_member ? 'left_group' : 'joined_group',
        group.group_id,
      )
      if (activityError) setError(`Group updated, but activity could not be recorded: ${activityError}`)
    } catch (membershipError) {
      setError(membershipError instanceof Error ? membershipError.message : 'Could not update group membership.')
    } finally {
      setBusyGroupId('')
    }
  }

  if (status === 'loading') {
    return <div className="communities-state"><p>Loading communities…</p></div>
  }

  if (status === 'unconfigured') {
    return (
      <div className="communities-state card">
        <UsersRound size={32} />
        <h1>Communities need a connection</h1>
        <p>Connect this app to Supabase and apply the built-in groups migration to enable groups.</p>
      </div>
    )
  }

  if (status === 'signed-out') {
    return (
      <div className="communities-state card">
        <UsersRound size={32} />
        <h1>Sign in to join communities</h1>
        <p>Log in to browse nationwide communities and manage your memberships.</p>
        <Link className="btn btn-primary" to="/auth">Log in</Link>
      </div>
    )
  }

  if (status === 'error') {
    return <p className="alert alert-error" role="alert">{error || 'Could not load communities.'}</p>
  }

  return (
    <section className="communities-page">
      <header className="communities-heading">
        <div>
          <p className="communities-eyebrow">Find your people</p>
          <h1>Communities</h1>
          <p className="muted">You can belong to General and one other community. Leave your current community to switch.</p>
        </div>
      </header>

      <div className="community-filters">
        <label className="community-search">
          <Search size={18} aria-hidden="true" />
          <input
            type="search"
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Search communities"
            aria-label="Search groups"
          />
        </label>
        <label className="community-filter">
          <span className="visually-hidden">Filter groups</span>
          <select value={filter} onChange={(event) => setFilter(event.target.value as GroupFilter)}>
            <option value="all">All groups</option>
            <option value="general">General community</option>
            <option value="niche">Niche groups</option>
            <option value="joined">Your groups</option>
          </select>
        </label>
      </div>

      {error && <p className="alert alert-error" role="alert">{error}</p>}
      <p className="muted" aria-live="polite">
        {loading ? 'Loading groups…' : `${visibleGroups.length} ${visibleGroups.length === 1 ? 'group' : 'groups'}`}
      </p>

      {!loading && visibleGroups.length === 0 && (
        <div className="card communities-empty">
          <h2>No groups found</h2>
          <p className="muted">
            {filter === 'joined' && !search.trim()
              ? 'You have not joined any groups yet.'
              : `No groups match “${search.trim()}” and the selected filter.`}
          </p>
        </div>
      )}

      <div className="community-grid">
        {visibleGroups.map((group) => {
          const isGeneral = group.group_type === 'general'
          const membershipLimitReached = group.group_type === 'niche' && !group.is_member && hasNicheMembership
          const Icon = isGeneral ? UsersRound : Tag
          return (
            <article className="community-card card" key={group.group_id}>
              <div className="community-card-top">
                <span className="community-icon"><Icon size={20} /></span>
                <span className="community-kind">
                  {isGeneral ? 'General community' : 'Niche group'}
                </span>
              </div>
              <h2>{group.group_value}</h2>
              <p className="community-description">
                {isGeneral
                  ? 'A shared community for every TOL member.'
                  : `Connect with members in ${group.group_value}.`}
              </p>
              <p className="community-members">
                <UsersRound size={16} aria-hidden="true" />
                {group.member_count} {group.member_count === 1 ? 'member' : 'members'}
              </p>
              <button
                className={group.is_member || isGeneral ? 'btn btn-secondary btn-block' : 'btn btn-primary btn-block'}
                type="button"
                disabled={!!busyGroupId || isGeneral || membershipLimitReached}
                onClick={() => void toggleMembership(group)}
              >
                {isGeneral
                  ? 'Always included'
                  : busyGroupId === group.group_id
                    ? 'Updating…'
                    : group.is_member
                      ? 'Leave group'
                      : membershipLimitReached ? 'Leave your current community to switch' : 'Join group'}
              </button>
              {group.is_member && (
                <button
                  className="btn btn-secondary btn-block"
                  type="button"
                  onClick={() => setOpenChatId((current) => current === group.group_id ? '' : group.group_id)}
                >
                  <MessageCircle size={16} aria-hidden="true" />
                  {openChatId === group.group_id ? 'Close chat' : 'Open community chat'}
                </button>
              )}
              {openChatId === group.group_id && (
                <CommunityChat
                  groupId={group.group_id}
                  groupName={group.group_value}
                  onClose={() => setOpenChatId('')}
                />
              )}
            </article>
          )
        })}
      </div>
    </section>
  )
}
