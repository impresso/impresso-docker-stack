const statusMessage = document.getElementById('status')
const victoriaLogs = '/int/logs/select/vmui/'

async function signIn() {
  let token
  try {
    token = window.localStorage.getItem('feathers-jwt')
  } catch {
    token = null
  }

  const response = await fetch('/int/logs/session', {
    method: 'POST',
    headers: token ? { Authorization: 'Bearer ' + token } : {},
    redirect: 'error',
  })

  if (response.status === 401 || response.status === 403) {
    statusMessage.textContent = 'Access denied. Sign in to Impresso with a staff account and try again.'
    return
  }
  if (!response.ok) {
    throw new Error('Impresso authentication is unavailable')
  }

  // Avoid a redirect loop in browsers that reject the session cookie.
  const session = await fetch(victoriaLogs, { method: 'HEAD', redirect: 'error' })
  if (!session.ok) {
    statusMessage.textContent = 'Could not open VictoriaLogs. Check that cookies are enabled and reload this page.'
    return
  }

  window.location.replace(victoriaLogs + window.location.hash)
}

signIn().catch(() => {
  statusMessage.textContent = 'Could not open VictoriaLogs. Try again in a moment.'
})
