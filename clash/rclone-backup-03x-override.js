// Clash Party (mihomo-party) global JS override:
// Route rclone backup traffic through low-multiplier (0.3X) nodes via PROCESS-NAME
// without affecting normal browsing, Google, or AI proxy groups.

const LOW_RATE_PATTERN = /\[?0\.3\s*x\]?|0\.3\s*倍/i
const AUTO_GROUP_NAME = '📦 Rclone 0.3X 自动'
const SELECT_GROUP_NAME = '📦 Rclone Backup'

function main(config) {
  try {
    if (!config || typeof config !== 'object') {
      return config
    }

    if (!Array.isArray(config.proxies) || !Array.isArray(config['proxy-groups']) || !Array.isArray(config.rules)) {
      return config
    }

    const managedRule = `PROCESS-NAME,rclone,${SELECT_GROUP_NAME}`

    const isUsableProxy = name => {
      if (typeof name !== 'string' || !name) {
        return false
      }
      return !(
        name.startsWith('Traffic:') ||
        name.startsWith('Expire:') ||
        name.startsWith('ExpireDate:') ||
        name.includes('剩余流量') ||
        name.includes('套餐到期') ||
        name.includes('下次重置')
      )
    }

    const proxyNames = [...new Set(
      config.proxies
        .map(proxy => proxy && proxy.name)
        .filter(isUsableProxy)
    )]

    const lowRateProxies = proxyNames.filter(name => LOW_RATE_PATTERN.test(name))

    // Fallback gracefully to existing select groups if a subscription temporarily has no 0.3X nodes
    const fallbackChoices = config['proxy-groups']
      .filter(group => group && group.type === 'select' && group.name && group.name !== SELECT_GROUP_NAME)
      .map(group => group.name)
      .filter(name => /google|proxy|global|final/i.test(name))
      .slice(0, 3)

    const autoChoices = lowRateProxies.length > 0
      ? lowRateProxies
      : (fallbackChoices.length > 0 ? fallbackChoices : proxyNames.slice(0, 5))

    if (autoChoices.length === 0) {
      return config
    }

    const autoGroup = {
      name: AUTO_GROUP_NAME,
      type: 'url-test',
      url: 'https://www.googleapis.com/generate_204',
      interval: 300,
      tolerance: 50,
      lazy: true,
      proxies: autoChoices
    }

    const selectGroup = {
      name: SELECT_GROUP_NAME,
      type: 'select',
      proxies: [...new Set([AUTO_GROUP_NAME, ...lowRateProxies, ...fallbackChoices])]
    }

    const upsertGroup = group => {
      const idx = config['proxy-groups'].findIndex(item => item && item.name === group.name)
      if (idx === -1) {
        const finalIdx = config['proxy-groups'].findIndex(item => item && item.name === 'Final')
        if (finalIdx === -1) {
          config['proxy-groups'].push(group)
        } else {
          config['proxy-groups'].splice(finalIdx, 0, group)
        }
      } else {
        config['proxy-groups'][idx] = group
      }
    }

    upsertGroup(selectGroup)
    upsertGroup(autoGroup)

    // Place PROCESS-NAME,rclone at the very top so it takes precedence over domain/fallback rules
    config.rules = config.rules.filter(
      rule => !(typeof rule === 'string' && /^PROCESS-NAME,rclone,/i.test(rule))
    )
    config.rules.unshift(managedRule)

    return config
  } catch (error) {
    console.error('[Rclone Backup 0.3X Override] Error:', error)
    return config
  }
}
