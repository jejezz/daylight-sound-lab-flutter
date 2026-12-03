//! 필터 미리듣기: 재생 출력 콜백에서 필터 [`Chain`]을 건다.
//!
//! 디코더 스레드에 걸면 링 버퍼(0.5초)만큼 늦게 들리거나, 버퍼를 비우고 다시 채우느라 끊긴다. 콜백에서 걸면 값을 바꾼
//! 소리가 장치 버퍼 하나 안에 들린다. 콜백의 규칙(할당·락 없음)을 지키려고:
//! - 새 체인은 제어 쪽(Dart 스레드)이 만들어 잠금 없는 큐([`rtrb`])로 보낸다.
//! - 바뀌어 나간 옛 체인은 콜백이 되돌림 큐로 돌려보내고, 제어 쪽이 다음에 보낼 때 해제한다.
//! - 바꿀 때 옛 체인과 새 체인을 [`FADE_MS`] 동안 섞어 딸깍 소리를 없앤다. 섞는 동안 온 값은 큐에서 기다리고, 끝나면
//!   그중 마지막 것만 건다 (슬라이더를 끄는 동안 쏟아지는 값을 다 거치지 않는다).
//! - 멈춰 있을 때는 섞지 않고 바로 바꾼다.
//!
//! 체인은 출력 샘플레이트로 만든다 (리샘플 뒤에 걸리므로). 리미터의 미리 보기 지연(5 ms)만큼 소리가 늦지만 위치 표시에는
//! 반영하지 않는다.

use rtrb::{Consumer, Producer, RingBuffer};

use super::filters::Chain;

/// 콜백이 한 번에 처리하는 프레임 수 (스택 버퍼 크기).
pub(crate) const BLOCK_FRAMES: usize = 512;
const FADE_MS: u32 = 20;
const QUEUE: usize = 32;
/// 되돌림 큐: 콜백이 내보내는 옛 체인. 보낼 때마다 비우므로 [QUEUE]+1개를 넘지 않는다.
const TRASH: usize = QUEUE * 2;

/// 콜백으로 보내는 새 설정. `None`이면 필터를 끈다.
type Message = Option<Box<Chain>>;

/// 제어 쪽: 새 체인을 보낸다.
pub(crate) struct LiveControl {
    tx: Producer<Message>,
    trash: Consumer<Box<Chain>>,
}

impl LiveControl {
    /// [chain]을 걸게 한다 (`None`이나 빈 체인이면 끈다). 큐가 차 있으면(콜백이 돌지 않음) `false`.
    pub fn send(&mut self, chain: Option<Chain>) -> bool {
        self.collect();
        let chain = chain.filter(|c| !c.is_empty()).map(Box::new);
        self.tx.push(chain).is_ok()
    }

    /// 콜백이 돌려보낸 옛 체인을 해제한다.
    pub fn collect(&mut self) {
        while let Ok(old) = self.trash.pop() {
            drop(old);
        }
    }
}

/// 콜백 쪽: 지금 체인을 건다.
pub(crate) struct LiveFilters {
    rx: Consumer<Message>,
    trash: Producer<Box<Chain>>,
    current: Option<Box<Chain>>,
    /// 바꾸기 전 체인(`None` = 필터 없음)과 남은 섞기 프레임.
    fading: Option<(Option<Box<Chain>>, usize)>,
    fade_len: usize,
    /// 섞는 동안 옛 체인이 처리할 사본.
    old: [f32; BLOCK_FRAMES * 2],
}

pub(crate) fn live(rate: u32) -> (LiveControl, LiveFilters) {
    let (tx, rx) = RingBuffer::new(QUEUE);
    let (trash_tx, trash_rx) = RingBuffer::new(TRASH);
    let fade_len = ((rate as u64 * FADE_MS as u64 / 1000) as usize).max(1);
    (
        LiveControl { tx, trash: trash_rx },
        LiveFilters { rx, trash: trash_tx, current: None, fading: None, fade_len, old: [0.0; BLOCK_FRAMES * 2] },
    )
}

impl LiveFilters {
    /// 큐에 온 새 설정을 받는다. [fade]가 거짓이면(멈춰 있음) 섞지 않고 바로 바꾼다.
    pub fn poll(&mut self, fade: bool) {
        if !fade {
            if let Some((prev, _)) = self.fading.take() {
                self.discard(prev);
            }
        } else if self.fading.is_some() {
            return; // 지금 섞기가 끝난 뒤에 받는다.
        }
        let mut latest: Option<Message> = None;
        while let Ok(m) = self.rx.pop() {
            if let Some(skipped) = latest.replace(m) {
                self.discard(skipped);
            }
        }
        let Some(next) = latest else { return };
        let prev = std::mem::replace(&mut self.current, next);
        if fade {
            self.fading = Some((prev, self.fade_len));
        } else {
            self.discard(prev);
        }
    }

    /// 탐색 뒤: 지금 체인의 상태를 지우고 섞기를 끝낸다.
    pub fn reset(&mut self) {
        if let Some((prev, _)) = self.fading.take() {
            self.discard(prev);
        }
        if let Some(c) = self.current.as_mut() {
            c.reset();
        }
    }

    /// 인터리브 스테레오 [buf]([BLOCK_FRAMES] 프레임 이하)를 제자리에서 처리한다.
    pub fn process(&mut self, buf: &mut [f32]) {
        debug_assert!(buf.len() <= self.old.len() && buf.len().is_multiple_of(2));
        let Some((mut prev, mut left)) = self.fading.take() else {
            if let Some(c) = self.current.as_mut() {
                c.process(buf);
            }
            return;
        };
        let n = buf.len().min(self.old.len());
        let old = &mut self.old[..n];
        old.copy_from_slice(&buf[..n]);
        if let Some(p) = prev.as_mut() {
            p.process(old);
        }
        if let Some(c) = self.current.as_mut() {
            c.process(&mut buf[..n]);
        }
        let total = self.fade_len as f32;
        for (out, was) in buf[..n].as_chunks_mut::<2>().0.iter_mut().zip(old.as_chunks::<2>().0) {
            let g = if left > 0 { 1.0 - left as f32 / total } else { 1.0 };
            out[0] = was[0] + (out[0] - was[0]) * g;
            out[1] = was[1] + (out[1] - was[1]) * g;
            left = left.saturating_sub(1);
        }
        if left > 0 {
            self.fading = Some((prev, left));
        } else {
            self.discard(prev);
        }
    }

    /// 옛 체인을 제어 쪽으로 돌려보낸다 (콜백에서 해제하지 않는다).
    fn discard(&mut self, chain: Message) {
        if let Some(c) = chain {
            if let Err(rtrb::PushError::Full(c)) = self.trash.push(c) {
                // 제어 쪽이 비우지 않는 비정상 상태: 해제하느니 새게 둔다.
                std::mem::forget(c);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::filters::Stage;

    const RATE: u32 = 48_000;

    fn block(v: f32) -> Vec<f32> {
        vec![v; BLOCK_FRAMES * 2]
    }

    fn gain(db: f32) -> Option<Chain> {
        Some(Chain::new(RATE, &[Stage::Gain { db }]).unwrap())
    }

    #[test]
    fn without_a_chain_the_sound_passes_unchanged() {
        let (_ctl, mut live) = live(RATE);
        live.poll(true);
        let mut b = block(0.25);
        live.process(&mut b);
        assert!(b.iter().all(|&s| s == 0.25));
    }

    #[test]
    fn a_new_chain_fades_in_over_20_ms_then_applies_fully() {
        let (mut ctl, mut live) = live(RATE);
        assert!(ctl.send(gain(-6.0206)));
        live.poll(true);
        let fade = (RATE * FADE_MS / 1000) as usize;
        let mut out = Vec::new();
        for _ in 0..4 {
            let mut b = block(1.0);
            live.process(&mut b);
            out.extend(b.chunks(2).map(|f| f[0]));
        }
        assert!(out[0] > 0.99, "starts from the old (unfiltered) sound");
        assert!((out[fade / 2] - 0.75).abs() < 0.01, "half way: {}", out[fade / 2]);
        assert!(out[fade..].iter().all(|&s| (s - 0.5).abs() < 1e-3));
        assert!(out.windows(2).all(|w| w[1] <= w[0] + 1e-6), "no jumps back up");
    }

    #[test]
    fn values_sent_during_a_fade_wait_and_only_the_last_one_is_used() {
        let (mut ctl, mut live) = live(RATE);
        ctl.send(gain(-6.0));
        live.poll(true);
        ctl.send(gain(-12.0));
        ctl.send(gain(-20.0));
        live.poll(true); // still fading: nothing taken
        let mut b = block(1.0);
        live.process(&mut b);
        live.process(&mut b);
        live.process(&mut b); // fade done
        live.poll(true);
        for _ in 0..4 {
            b = block(1.0);
            live.process(&mut b);
        }
        assert!((b[0] - 0.1).abs() < 1e-3, "-20 dB: {}", b[0]);
        ctl.collect();
        assert!(live.trash.slots() == TRASH, "replaced chains went back to be freed");
    }

    #[test]
    fn when_paused_the_change_is_instant_and_off_removes_the_filter() {
        let (mut ctl, mut live) = live(RATE);
        ctl.send(gain(-6.0206));
        live.poll(false);
        let mut b = block(1.0);
        live.process(&mut b);
        assert!((b[0] - 0.5).abs() < 1e-3);
        ctl.send(None);
        live.poll(false);
        let mut b = block(1.0);
        live.process(&mut b);
        assert_eq!(b[0], 1.0);
    }

    #[test]
    fn reset_clears_filter_state_without_dropping_the_chain() {
        let (mut ctl, mut live) = live(RATE);
        ctl.send(Some(Chain::new(RATE, &[Stage::HighPass { freq: 1000.0, order: 4 }]).unwrap()));
        live.poll(false);
        let mut b = block(1.0);
        live.process(&mut b); // DC through a high-pass: decays toward 0
        live.reset();
        let mut b = block(1.0);
        live.process(&mut b);
        // 상태가 남아 있으면 이미 가라앉은 DC라 0에 가깝다. 새 상태면 계단의 앞을 통과시킨다.
        assert!(b[0] > 0.5, "fresh state passes the first step: {}", b[0]);
        assert!(b[b.len() - 2].abs() < 0.05, "and still filters: {}", b[b.len() - 2]);
    }
}
