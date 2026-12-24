"""
    NPRandom

numpy's `np.random.default_rng(seed)`, for the draws the package makes: `permutation(n)` and `integers(n)`. The Python
version drew with numpy, and these functions give the same numbers for the same seed, so that a Julia build retires,
duplicates and samples the same units as a Python build did, until a pool's gas duplication draws a different number
of times (`match_gas`).

numpy seeds its default bit generator, PCG64, through `SeedSequence`, which hashes the seed into 128 bits of state
and 128 bits of increment. PCG64 is a 128-bit linear congruential generator whose 64-bit output is the XOR of the
state's two halves, rotated right by the state's top six bits (XSL RR). `Generator.permutation(n)` shuffles
`0:n-1` with a Fisher-Yates loop whose bounded draws use masked rejection on 32-bit outputs, and
`Generator.integers(n)` uses Lemire's method on 32-bit outputs; a 64-bit output supplies two 32-bit outputs, low
half first. Sources: numpy's `bit_generator.pyx` (SeedSequence), `pcg64.h`, `_generator.pyx` (`_shuffle_raw`) and
`distributions.c` (`random_interval`, `random_bounded_uint64`). The tests compare draws with ones recorded from numpy
2.5.5.
"""
module NPRandom

const INIT_A = 0x43b0d7e5
const MULT_A = 0x931e8875
const INIT_B = 0x8b51f9dd
const MULT_B = 0x58f38ded
const MIX_MULT_L = 0xca01f9dd
const MIX_MULT_R = 0x4973f715
const XSHIFT = 16
const POOL_SIZE = 4
const PCG_MULTIPLIER = (UInt128(0x2360ed051fc65da4) << 64) | UInt128(0x4385df649fccf645)

"""The seed as numpy splits a non-negative integer into 32-bit words, least significant first."""
function seed_words(seed::Integer)
    seed >= 0 || throw(ArgumentError("the seed must be a non-negative integer"))
    seed == 0 && return UInt32[0]
    n, words = BigInt(seed), UInt32[]
    while n > 0
        push!(words, UInt32(n & 0xffffffff))
        n >>= 32
    end
    return words
end

function hashmix(value::UInt32, hash_const::Base.RefValue{UInt32})
    value ⊻= hash_const[]
    hash_const[] *= MULT_A
    value *= hash_const[]
    return value ⊻ (value >> XSHIFT)
end

function mix(x::UInt32, y::UInt32)
    result = MIX_MULT_L * x - MIX_MULT_R * y
    return result ⊻ (result >> XSHIFT)
end

"""`SeedSequence(seed).generate_state(n_words, np.uint64)`."""
function seed_state(seed::Integer, n_words::Integer=4)
    entropy = seed_words(seed)
    hash_const = Ref(INIT_A)
    pool = [hashmix(i <= length(entropy) ? entropy[i] : UInt32(0), hash_const) for i in 1:POOL_SIZE]
    for i_src in 1:POOL_SIZE, i_dst in 1:POOL_SIZE
        i_src == i_dst || (pool[i_dst] = mix(pool[i_dst], hashmix(pool[i_src], hash_const)))
    end
    for i_src in (POOL_SIZE + 1):length(entropy), i_dst in 1:POOL_SIZE
        pool[i_dst] = mix(pool[i_dst], hashmix(entropy[i_src], hash_const))
    end
    words = Vector{UInt32}(undef, 2 * n_words)
    h = INIT_B
    for i in eachindex(words)
        value = pool[mod1(i, POOL_SIZE)] ⊻ h
        h *= MULT_B
        value *= h
        words[i] = value ⊻ (value >> XSHIFT)
    end
    return [UInt64(words[2i - 1]) | (UInt64(words[2i]) << 32) for i in 1:n_words]
end

"""PCG64 as numpy implements it, with the 32-bit buffer that `next_uint32` uses."""
mutable struct PCG64
    state::UInt128
    inc::UInt128
    has_uint32::Bool
    uinteger::UInt32
end

"""`np.random.default_rng(seed)`: PCG64 seeded through SeedSequence."""
function default_rng(seed::Integer)
    s = seed_state(seed)
    initstate = (UInt128(s[1]) << 64) | s[2]
    initseq = (UInt128(s[3]) << 64) | s[4]
    rng = PCG64(UInt128(0), (initseq << 1) | 1, false, UInt32(0))
    step!(rng)
    rng.state += initstate
    step!(rng)
    return rng
end

step!(rng::PCG64) = (rng.state = rng.state * PCG_MULTIPLIER + rng.inc)

function next_uint64!(rng::PCG64)
    step!(rng)
    s = rng.state
    return bitrotate((s >> 64) % UInt64 ⊻ s % UInt64, -Int(s >> 122))
end

function next_uint32!(rng::PCG64)
    if rng.has_uint32
        rng.has_uint32 = false
        return rng.uinteger
    end
    next = next_uint64!(rng)
    rng.has_uint32 = true
    rng.uinteger = (next >> 32) % UInt32
    return next % UInt32
end

"""numpy's `random_interval`: a draw from 0:max by masked rejection."""
function random_interval!(rng::PCG64, max::UInt64)
    max == 0 && return UInt64(0)
    mask = max
    for s in (1, 2, 4, 8, 16, 32)
        mask |= mask >> s
    end
    if max <= 0xffffffff
        while true
            value = UInt64(next_uint32!(rng)) & mask
            value <= max && return value
        end
    end
    while true
        value = next_uint64!(rng) & mask
        value <= max && return value
    end
end

"""numpy's `random_bounded_uint64` with Lemire's method (`use_masked=False`): a draw from 0:`rng_max`."""
function bounded_uint64!(rng::PCG64, rng_max::UInt64)
    rng_max == 0 && return UInt64(0)
    if rng_max <= 0xffffffff
        rng_max == 0xffffffff && return UInt64(next_uint32!(rng))
        rng_excl = UInt32(rng_max) + UInt32(1)
        m = UInt64(next_uint32!(rng)) * rng_excl
        leftover = m % UInt32
        if leftover < rng_excl
            threshold = (typemax(UInt32) - UInt32(rng_max)) % rng_excl
            while leftover < threshold
                m = UInt64(next_uint32!(rng)) * rng_excl
                leftover = m % UInt32
            end
        end
        return m >> 32
    end
    rng_max == typemax(UInt64) && return next_uint64!(rng)
    rng_excl = rng_max + UInt64(1)
    m = UInt128(next_uint64!(rng)) * rng_excl
    leftover = m % UInt64
    if leftover < rng_excl
        threshold = (typemax(UInt64) - rng_max) % rng_excl
        while leftover < threshold
            m = UInt128(next_uint64!(rng)) * rng_excl
            leftover = m % UInt64
        end
    end
    return (m >> 64) % UInt64
end

"""`Generator.integers(n)`: a draw from 0:n-1 (numpy's value, counted from 0)."""
function integers(rng::PCG64, n::Integer)
    n > 0 || throw(ArgumentError("high must be positive"))
    return Int(bounded_uint64!(rng, UInt64(n - 1)))
end

"""`Generator.permutation(n)`: a shuffle of 0:n-1 (numpy's values, counted from 0)."""
function permutation(rng::PCG64, n::Integer)
    x = collect(0:(n - 1))
    for i in (n - 1):-1:1
        j = Int(random_interval!(rng, UInt64(i)))
        x[i + 1], x[j + 1] = x[j + 1], x[i + 1]
    end
    return x
end

end
