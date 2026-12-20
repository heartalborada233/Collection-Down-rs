use super::{Catalog, Node, Package, Target};
use crate::bili::{
    core::{BiliSimpleClient, LotteryItem},
    data::{LotteryListItem, RedeemItem, RedeemItemType, SearchItemType, SuitComponentResponse},
    errors::BiliError,
};
use futures_util::{StreamExt, stream};
use std::collections::HashSet;

impl Catalog {
    pub async fn load(client: &BiliSimpleClient, target: Target) -> Result<Self, BiliError> {
        let mut catalog = Self {
            root: Node::new(&target.name, target.id),
            target,
            warnings: Vec::new(),
        };
        match catalog.target.kind {
            SearchItemType::SUIT => {
                let id = catalog.target.id;
                catalog.root = Node::suit(id, client.get_component_detail(id).await?)?;
            }
            SearchItemType::DLCACT => catalog.collection(client).await?,
            SearchItemType::NONE => return Err(BiliError::Fallback("未知的资源类型".into())),
        }
        if catalog.root.children.is_empty() {
            return Err(BiliError::Fallback(
                catalog
                    .warnings
                    .into_iter()
                    .next()
                    .unwrap_or_else(|| "没有可下载的资源，请检查类型和 ID".into()),
            ));
        }
        Ok(catalog)
    }

    async fn collection(&mut self, client: &BiliSimpleClient) -> Result<(), BiliError> {
        let id = self.target.id;
        let (detail, pools) =
            tokio::join!(client.get_act_detail(id), client.get_act_all_lotteries(id));
        let mut media = None;
        let mut pools = match (detail, pools) {
            (Ok(detail), pools) => {
                media = Some(Node::activity(&detail));
                self.root = Node::new(detail.title, id);
                pools
                    .ok()
                    .filter(|p| p.iter().any(|v| v.id != 0))
                    .unwrap_or(detail.lottery_list)
            }
            (Err(e), pools) => {
                self.warnings.push(format!("活动素材 · {e}"));
                pools?
            }
        };
        let mut seen = HashSet::new();
        pools.retain(|p| p.id > 0 && seen.insert(p.id));
        if pools.is_empty() {
            pools.push(LotteryListItem {
                id: 0,
                name: "全部卡池".into(),
                ..Default::default()
            });
        }
        let mut shared = Node::new("共享奖励", 0);
        let mut shared_ids = HashSet::new();
        let mut results = stream::iter(pools)
            .map(|pool| async move {
                let result = client.get_lottery_items(id, pool.id).await;
                (pool, result)
            })
            .buffered(3);
        while let Some((pool, result)) = results.next().await {
            let items = match result {
                Ok(items) => items,
                Err(e) => {
                    self.warnings.push(format!("{} · {e}", pool.name));
                    continue;
                }
            };
            self.add_pool(client, pool, items, &mut shared, &mut shared_ids)
                .await;
        }
        self.root.push(shared);
        if let Some(media) = media {
            self.root.push(media);
        }
        Ok(())
    }

    pub(super) async fn add_pool(
        &mut self,
        client: &BiliSimpleClient,
        pool: LotteryListItem,
        items: LotteryItem,
        shared: &mut Node,
        shared_ids: &mut HashSet<u64>,
    ) {
        let mut section = Node::new(pool.name, pool.id);
        let mut cards = Node::new("典藏卡", 0);
        let mut rewards = Node::new("收藏奖励", 0);
        let mut ids = HashSet::new();
        let act_id = self.target.id;
        let card_node = |card| Node::card(&section.name, card, act_id, pool.id);
        for card in items.card_list {
            if ids.insert(card.id) {
                cards.push(card_node(card));
            }
        }
        for reward in items.collect_list {
            let is_shared = reward.lottery_id == Some(0);
            if is_shared && !shared_ids.insert(reward.collect_id) {
                continue;
            }
            if let Some(card) = reward.card {
                if is_shared {
                    shared.push(card_node(card));
                } else if ids.insert(card.id) {
                    cards.push(card_node(card));
                }
            } else {
                let parent = if is_shared {
                    &mut *shared
                } else {
                    &mut rewards
                };
                parent.push(self.reward(client, reward, &section.name).await);
            }
        }
        section.push(cards);
        section.push(rewards);
        self.root.push(section);
    }

    async fn reward(&mut self, client: &BiliSimpleClient, reward: RedeemItem, pool: &str) -> Node {
        use RedeemItemType::*;
        let mut group = Node::new(reward.name, reward.collect_id);
        if matches!(
            reward.item_type,
            Emoji | DynamicEmoji | Suit | MaterialCombination | LimitMaterialCombination
        ) {
            let mut unique = HashSet::new();
            let mut components = stream::iter(
                reward
                    .item_ids
                    .iter()
                    .copied()
                    .filter(|id| unique.insert(*id)),
            )
            .map(|id| async move {
                let result = client
                    .get_component_detail(id)
                    .await
                    .and_then(|data| Ok(Node::suit(id, data)?));
                (id, result)
            })
            .buffered(4);
            while let Some((id, result)) = components.next().await {
                match result {
                    Ok(component) if !component.children.is_empty() => {
                        group.push_component(component)
                    }
                    Ok(_) => self.warnings.push(format!("组件 {id} 没有资源")),
                    Err(e) => self.warnings.push(format!("组件 {id} · {e}")),
                }
            }
        }
        if group.children.is_empty() {
            let name = group.name.clone();
            let package_name = if reward.lottery_id == Some(0) {
                &name
            } else {
                pool
            };
            let package = Package::new("杂项", package_name);
            group.file("奖励图", &reward.image, package.stem(&name));
            if matches!(reward.item_type, Pendant) {
                for id in reward.item_ids {
                    let result = client
                        .get_component_detail(id)
                        .await
                        .and_then(|data| Ok(group.reward_pendant(id, data, &package)?));
                    if let Err(e) = result {
                        self.warnings.push(format!("挂件 {id} · {e}"));
                    }
                }
            }
        }
        group
    }
}

impl Node {
    pub(super) fn reward_pendant(
        &mut self,
        id: u64,
        data: SuitComponentResponse,
        package: &Package,
    ) -> serde_json::Result<()> {
        // 查询单个挂件有时会返回整个套装。只取本次奖励对应的挂件。
        let props = if data.part_id == 1 {
            Some(serde_json::from_value(data.properties)?)
        } else {
            data.items
                .pendant
                .unwrap_or_default()
                .into_iter()
                .find(|p| p.id == id)
                .map(|p| p.properties)
        };
        if let Some(props) = props {
            let prefix = self.name.clone();
            self.pendant(props, package, &prefix);
        }
        Ok(())
    }

    pub(super) fn push_component(&mut self, component: Self) {
        // 单件部件沿用分组的显示名，保存路径仍包含原来的组件名。
        for mut part in component.children {
            if part.children.len() == 1 {
                let mut item = part.children.remove(0);
                item.name = part.name;
                self.push(item);
            } else {
                self.push(part);
            }
        }
    }
}
