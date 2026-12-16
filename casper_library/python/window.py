from cmath import exp
from math import acos, acosh, cos, cosh, exp as real_exp, pi, sin, sqrt

# Keep this fallback in the standard library so it can run inside MATLAB.

def hanning(M):
  if M == 1:
    return [1.0]
  return [0.5 - 0.5*cos(2*pi*n/(M-1)) for n in range(M)]

def blackman(M):
  if M == 1:
    return [1.0]
  return [0.42 - 0.5*cos(2*pi*n/(M-1)) + 0.08*cos(4*pi*n/(M-1)) for n in range(M)]

def hamming(M):
  if M == 1:
    return [1.0]
  return [0.54 - 0.46*cos(2*pi*n/(M-1)) for n in range(M)]

def bartlett(M):
  return [1 - abs(2*n/(M-1) - 1) for n in range(M)]

def barthannwin(M):
  x = [n/(M-1) - 0.5 for n in range(M)]
  return [0.62 - 0.48*abs(t) + 0.38*cos(2*pi*t) for t in x]

def _cosine_sum(M, coefficients):
  return [
    sum(c*cos(2*pi*k*n/(M-1)) for k, c in enumerate(coefficients))
    for n in range(M)
  ]

def blackmanharris(M):
  return _cosine_sum(M, (0.35875, -0.48829, 0.14128, -0.01168))

def bohmanwin(M):
  x = [abs(2*n/(M-1) - 1) for n in range(1, M-1)]
  return [0.0] + [(1-t)*cos(pi*t) + sin(pi*t)/pi for t in x] + [0.0]

def _fft(values):
  """Forward transform for a power-of-two length."""
  size = len(values)
  result = list(values)
  j = 0
  for i in range(1, size):
    bit = size >> 1
    while j & bit:
      j ^= bit
      bit >>= 1
    j ^= bit
    if i < j:
      result[i], result[j] = result[j], result[i]
  width = 2
  while width <= size:
    half = width // 2
    weights = [exp(-2j*pi*k/width) for k in range(half)]
    for start in range(0, size, width):
      for k, weight in enumerate(weights):
        left = start+k
        right = left+half
        even, odd = result[left], weight*result[right]
        result[left], result[right] = even+odd, even-odd
    width *= 2
  return result

def _dft(values):
  """Use Bluestein's convolution for lengths that are not powers of two."""
  size = len(values)
  if (size & (size-1)) == 0:
    return _fft(values)
  padded = 1 << (2*size-2).bit_length()
  chirp = [exp(-1j*pi*(k*k % (2*size))/size) for k in range(size)]
  a = [v*c for v, c in zip(values, chirp)] + [0]*(padded-size)
  b = [c.conjugate() for c in chirp] + [0]*(padded-2*size+1)
  b.extend(b[k] for k in range(size-1, 0, -1))
  product = [(x*y).conjugate() for x, y in zip(_fft(a), _fft(b))]
  return [x.conjugate()*c/padded for x, c in zip(_fft(product), chirp)]

def chebwin(M):
  order = M-1
  beta = cosh(acosh(10**(100/20))/order)
  spectrum = []
  for k in range(M):
    x = beta*cos(pi*k/M)
    if x > 1:
      p = cosh(order*acosh(x))
    elif x < -1:
      p = (-1)**order*cosh(order*acosh(-x))
    else:
      p = cos(order*acos(x))
    spectrum.append(p if M % 2 else p*exp(1j*pi*k/M))
  w = [value.real for value in _dft(spectrum)]
  half = (M+1)//2
  if M % 2:
    w = w[1:half][::-1] + w[:half]
  else:
    w = w[1:half+1][::-1] + w[1:half+1]
  peak = max(w)
  return [value/peak for value in w]

def flattopwin(M):
  return _cosine_sum(M, (0.21557895, -0.41663158, 0.277263158, -0.083578947, 0.006947368))

def gausswin(M):
  return [real_exp(-0.5*(2.5*(2*n/(M-1) - 1))**2) for n in range(M)]

def _bessel_i0(x):
  total = term = 1.0
  k = 1
  while term > total*1e-16:
    term *= (x/(2*k))**2
    total += term
    k += 1
  return total

def kaiser(M):
  beta = 0.5
  peak = _bessel_i0(beta)
  return [_bessel_i0(beta*sqrt(1 - (2*n/(M-1) - 1)**2))/peak
          for n in range(M)]

def nuttallwin(M):
  return _cosine_sum(M, (0.3635819, -0.4891775, 0.1365995, -0.0106411))

def parzenwin(M):
  x = [abs(2*n+1-M)/M for n in range(M)]
  return [1 - 6*t*t*(1-t) if t <= 0.5 else 2*(1-t)**3 for t in x]

def rectwin(M):
  return [1.0]*M

def tukeywin(M):
  x = [abs(2*n/(M-1) - 1) for n in range(M)]
  return [1.0 if t <= 0.5 else 0.5*(1 + cos(2*pi*(t-0.5))) for t in x]

def triang(M):
  denominator = M + M % 2
  return [1 - abs(2*n+1-M)/denominator for n in range(M)]

_WINDOWS = {
  'bartlett': bartlett,
  'barthannwin': barthannwin,
  'blackman': blackman,
  'blackmanharris': blackmanharris,
  'bohamwin': bohmanwin,
  'bohmanwin': bohmanwin,
  'chebwin': chebwin,
  'flattopwin': flattopwin,
  'gausswin': gausswin,
  'hamming': hamming,
  'hann': hanning,
  'hanning': hanning,
  'kaiser': kaiser,
  'nuttallwin': nuttallwin,
  'parzenwin': parzenwin,
  'rectwin': rectwin,
  'tukeywin': tukeywin,
  'triang': triang,
}

def window(wintype, N):
  """Return a stock window or call a user window by its saved name."""
  winmethod = _WINDOWS.get(wintype)
  if winmethod is None:
    winmethod = globals().get(wintype)
    if callable(winmethod):
      return winmethod(N)
    raise RuntimeError("Couldn't find window method '%s'" % wintype)
  if N < 1:
    return []
  if N == 1:
    return [1.0]
  return winmethod(N)

def sinc(xlist):
  if not isinstance(xlist, list):
      return sinc([xlist])[0]
  rv = []
  for x in xlist:
    try:
      rv += [sin(pi*x) / (pi*x)]
    except ZeroDivisionError:
      rv += [1.0]
  return rv
