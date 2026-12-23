import { gsap } from 'gsap'
import LargePlayAnimation from 'animation/large_play_animation'
import PlayAnimation from 'animation/play_animation'

const frames = () => new Promise((resolve) => setTimeout(resolve, 80))

const spinning = () =>
  gsap.globalTimeline.getChildren(true, true, true).filter((t) => t.repeat() === -1 && t.isActive()).length

const largePlay = () => {
  document.body.innerHTML = `
    <svg class="largePlaySVG">
      <circle class="outline"/>
      <circle class="dotty"/>
      <circle class="centerCircle"/>
      <path class="icon"/>
      <g class="pauseContainer"><g class="pauseLoopGroup"></g></g>
      <g class="pauseGroup"><line/><line/></g>
    </svg>`
  return new LargePlayAnimation()
}

const rowPlay = () => {
  document.body.innerHTML = `
    <svg id="playAnimationSVG">
      <mask><circle class="dotty"/><g class="spinballGroup"></g></mask>
      <circle class="outline"/>
      <g class="iconGroup"><path class="icon"/></g>
      <g class="pauseGroup"></g>
    </svg>
    <a><svg class="playIconSymbol"></svg></a>`
  return new PlayAnimation(document.querySelector('.playIconSymbol'))
}

afterEach(() => {
  gsap.globalTimeline.getChildren(true, true, true).forEach((t) => t.kill())
  document.body.innerHTML = ''
})

describe.each([['LargePlayAnimation', largePlay], ['PlayAnimation', rowPlay]])('%s', (_name, build) => {
  it('does not spin before anything plays', async () => {
    build()
    await frames()
    expect(spinning()).toBe(0)
  })

  it('spins while loading and stops once the pause button shows', async () => {
    const animation = build()
    animation.loadingAnimation()
    await frames()
    expect(spinning()).toBeGreaterThan(0)

    animation.pausingAnimation()
    await frames()
    animation.tl.progress(1)
    await frames()
    expect(spinning()).toBe(0)
  })

  it('stops when loading is interrupted, and spins on the next load', async () => {
    const animation = build()
    animation.loadingAnimation()
    await frames()
    animation.showPlayButton()
    await frames()
    expect(spinning()).toBe(0)

    animation.loadingAnimation()
    await frames()
    expect(spinning()).toBeGreaterThan(0)
  })

  it('stops when a repeat load snaps to the pause button', async () => {
    const animation = build()
    animation.loadingAnimation()
    await frames()
    animation.showPauseButton()
    await frames()
    expect(spinning()).toBe(0)
  })

  it('stops when it is reset while loading', async () => {
    const animation = build()
    animation.loadingAnimation()
    await frames()
    animation.reset()
    await frames()
    expect(spinning()).toBe(0)
  })
})
