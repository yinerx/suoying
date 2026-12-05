// 空状态，移植自 SwitcherEmptyState.swift：朱砂小竖线 + 衬线文案，不是玻璃。

import { Text, View } from "nsh";
import type { Palette } from "./palette";
import type { SwitcherState } from "./protocol";

export function EmptyState(props: { state: () => SwitcherState; palette: () => Palette }) {
  const p = () => props.palette();
  return (
    <View style={{ flex: 1, alignItems: "center", justifyContent: "center" }}>
      <View
        style={{
          flexDirection: "row",
          alignItems: "center",
          gap: 10,
          paddingHorizontal: 18,
          paddingVertical: 14,
          borderRadius: 14,
          backgroundColor: p().emptyCardFill,
          borderWidth: 0.75,
          borderColor: p().thumbHairline,
        }}
      >
        <View style={{ width: 3, height: 20, borderRadius: 1.5, backgroundColor: p().accent }} />
        <Text
          style={{
            fontSize: 14,
            fontWeight: 500,
            fontFamily: "'New York', 'Songti SC', 'Noto Serif CJK SC', serif",
            color: p().primaryText,
          }}
        >
          {props.state().strings.empty}
        </Text>
      </View>
    </View>
  );
}
